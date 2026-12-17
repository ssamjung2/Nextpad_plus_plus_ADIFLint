// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's benchmark (ADIFLINT_TEST_MAP_BENCHMARK; tools/map-benchmark.sh): the Map's frames timed while it is
// dragged, panned, pinched, zoomed, turned (the globe) and hovered, on generated logs of 10,000, 30,000 and 100,000 QSOs, a frame
// and a layer at a time (the Map's signposts, read through its timing hook), written as a Markdown table and a TSV; and the Map's
// first open (its window made from its parts and shown, then until the log is on it), in the results' setup. It measures and
// checks nothing.
//
// Modes:    the benchmark only, its ini and park list seeded first (seedIni); the run then ends, exit 0, with no tear-down.
// Env:      ADIFLINT_BENCH_OUT (the results: OUT.md and OUT.tsv, and the logs in OUT-logs/), ADIFLINT_BENCH_LOGS (the logs' sizes,
//           "10000,30000,100000"), ADIFLINT_BENCH_SETS (the scenario sets, "matrix,layers,night,gestures"), ADIFLINT_BENCH_ONLY
//           (only the scenarios whose names contain one of these, comma-separated), ADIFLINT_BENCH_STEPS (steps a scenario, 60),
//           ADIFLINT_BENCH_PICTURES (a folder: each scenario's settled picture, before its steps, as raw RGBA bytes, to compare
//           two builds; the Spots layer's fade and ages follow the clock, so its pictures differ from run to run, and
//           ADIFLINT_BENCH_NO_SPOTS=1 leaves the layer off everywhere), ADIFLINT_BENCH_CACHES=1 (what the Map keeps after each
//           scenario, in the results), ADIFLINT_BENCH_GAP (seconds the run loop runs between steps, untimed: each frame then alone,
//           as the one drawn when a gesture ends; or, short, the run loop's turns between a gesture's events, where timers such as
//           the list's refill land). The set "hover" pictures the map with the pointer on a contact, a worked county and a park.
//           The set "frames" times the frames that aren't a gesture's: a key pressed once (a single step, drawn at once, as a
//           gesture's end draws its frame), hover across the eastern US, the spots' tick (Live's minute) and a setting changed (POTA's
//           labels), each on Equirectangular at 4x and the globe, and the single step by Night. The set "terrain" shows the
//           terrain alone on the default layers and with the heavy ones, every projection at 1x and 4x, by day and by Night: with
//           ADIFLINT_BENCH_PICTURES and ADIFLINT_BENCH_SHOWN its settled pictures, drawn and as the window server shows them.
//           Each gesture ends as a person's does (the drag's mouseUp, the pan's momentum's end, the pinch's phase, the keys' keyUp,
//           the wheel's quiet time): that end is timed until its frame is committed, with when the list's refill lands. The set
//           "ends" does each gesture (drag, pan, pinch, wheel, keys) on every projection at 1x, 4x and 30x, by day and by Night,
//           ending away from where it began; with ADIFLINT_BENCH_PICTURES each scenario's picture at its end is kept too
//           (NAME.end.rgba), and the results say whether it is the one drawn with nothing kept, whether the picture shown is it
//           (unmoved, drawn for the view as it is), and whether what the window server shows is what drawing every layer again
//           shows (held whole: no layer left stale). The set "pinch" does a large pinch in (from 1x, 10.5 times) and out (from 8x, to the
//           floor), flat and on the globe: its steps' frames part-way through (Frames drawn) and the longest step (Worst); the set
//           "globe" turns and zooms the globe at 0.25 (its floor), 1x and 4x. With ADIFLINT_BENCH_PICTURES a drag's, a pan's or a
//           pinch's picture half-way is kept as the window server shows it (NAME.during.rgba): the moved or turned picture. The set
//           "zooms" drags and pinches the globe at each of ADIFLINT_BENCH_ZOOMS_GLOBE ("0.25,0.5,1,1.5,2,3,4,8,16") and Equirectangular
//           at each of ADIFLINT_BENCH_ZOOMS_FLAT ("1,2,4,8"). The set "sharp" drags the globe at each of ADIFLINT_BENCH_ZOOMS_SHARP
//           ("0.25,0.5,0.75,1,1.25,1.5,2"), default and heavy layers, by day and by Night, with the marks, hover and the chrome hidden,
//           and compares its last step's picture (turned) with its end's sharp one at the same centre, as the window server shows them:
//           the share of pixels more than 8, 32 and 64 levels apart and the mean (in the results), and for the worst of each log, layer
//           set and palette a map of where (OUT-sharp-KIND.png). With ADIFLINT_BENCH_PICTURES it keeps both (NAME.during.rgba,
//           NAME.sharp.rgba), with the clear rect and the turn's state (NAME.txt). The set "texture" makes
//           the globe's turn's pictures at once at each of ADIFLINT_BENCH_TEXTURE_ZOOMS ("0.25,1,2,4"): their time and their tiles'
//           (in the notes). Before a scenario's steps the benchmark waits for what the Map makes ahead for a gesture (the globe's
//           turn's pictures), as a person looks at the map before dragging it; how long it took and its longest tile are in the notes.
//           Each scenario counts its steps drawn and those the globe's turn showed (turned), how far the globe's middle turned before
//           the first step drawn (turnedUntil, degrees), and the main thread's longest hold in the run loop between its steps
//           (holdLongest: the slices of what the Map makes meanwhile, its timers, the run loop's commits). The set "reach" turns the
//           globe at 0.25, 0.5 and 1x by held arrow keys (30 repeats at the key repeat's interval, NSEvent's keyRepeatInterval, or
//           ADIFLINT_BENCH_KEY_GAP seconds) and by a drag half way round (8 points a step from the map's middle); the set "making"
//           chooses the globe from a flat map with its layers on and runs the run loop until the turn's pictures are made: how long,
//           and the longest hold meanwhile (the globe's first frame, timed as its one step, apart). ADIFLINT_BENCH_FOOTPRINT=1 adds the
//           memory after each scenario by store: the footprint tool's categories (fp:IOSurface, the layers' backing stores; fp:IOKit and
//           the like, the GPU's textures) and the Map's own (store:NAME, its test hooks' estimates of each picture layer's backing store,
//           the turn's textures and the terrain's images), MB. ADIFLINT_BENCH_SHOWN=1 with ADIFLINT_BENCH_PICTURES keeps each settled
//           picture as the window server shows it too (NAME.shown.rgba). ADIFLINT_BENCH_CONTACT=1 does every scenario with New QSO
//           open and a contact in it (its call and its grid square: marked on the map, by a build that marks it). The set "typing"
//           types calls into New QSO a key a step, the Map open beside it: what a key costs, the fields handed on and the Map's frame.
// See:      tools/map-benchmark.sh; Panels/Map/MapSignposts.h for the intervals.

#import "Harness.h"
#import "Parts.h"

#include <CommonCrypto/CommonDigest.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <sys/sysctl.h>

#include <cmath>
#include <fstream>
#include <sstream>

#import <QuartzCore/QuartzCore.h>

#include "adif_world.h"
#include "adif_worked.h"

namespace mapbenchmark {

#pragma mark - Generated logs and parks

namespace {

// A small, fixed random source (splitmix64): the same numbers on every Mac and compiler, unlike <random>'s distributions.
struct Random {
    uint64_t s;
    explicit Random(uint64_t seed) : s(seed) {}
    uint64_t next() {
        uint64_t z = (s += 0x9E3779B97F4A7C15ull);
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
        return z ^ (z >> 31);
    }
    double unit() { return (double)(next() >> 11) / 9007199254740992.0; }  // [0, 1)
    size_t below(size_t n) { return n ? (size_t)(unit() * (double)n) : 0; }
    double between(double a, double b) { return a + (b - a) * unit(); }
    template <typename T> size_t weighted(const std::vector<std::pair<T, double>> &w) {
        double total = 0;
        for (const auto &p : w) total += p.second;
        double x = unit() * total;
        for (size_t i = 0; i < w.size(); ++i)
            if ((x -= w[i].second) < 0) return i;
        return w.size() - 1;
    }
};

// A DXCC entity as the country file has it (beside the plugin): its call prefix, continent, zones and place.
struct Entity {
    std::string prefix, cont;
    int dxcc = 0, cq = 0, itu = 0;
    double lat = 0, lon = 0;  // east positive (the file's longitude is west positive)
};

std::vector<Entity> entities() {
    std::vector<Entity> out;
    std::string dylib = argv[1];
    std::ifstream in(dylib.substr(0, dylib.find_last_of('/')) + "/cty.csv");
    std::string line;
    while (std::getline(in, line)) {
        std::vector<std::string> f;
        std::stringstream ss(line);
        for (std::string x; std::getline(ss, x, ',');) f.push_back(x);
        if (f.size() < 10) continue;
        size_t n = f.size();
        Entity e;
        e.prefix = f[0], e.dxcc = std::atoi(f[n - 8].c_str()), e.cont = f[n - 7], e.cq = std::atoi(f[n - 6].c_str());
        e.itu = std::atoi(f[n - 5].c_str()), e.lat = std::atof(f[n - 4].c_str()), e.lon = -std::atof(f[n - 3].c_str());
        if (e.prefix.empty() || e.prefix.find('/') != std::string::npos || e.prefix[0] == '*' || !e.dxcc) continue;
        out.push_back(e);
    }
    return out;
}

std::string grid(double lat, double lon, int chars) {
    lon = std::clamp(lon + 180, 0.0, 359.9999), lat = std::clamp(lat + 90, 0.0, 179.9999);
    std::string g;
    g += (char)('A' + (int)(lon / 20)), g += (char)('A' + (int)(lat / 10));
    g += (char)('0' + (int)std::fmod(lon, 20) / 2), g += (char)('0' + (int)std::fmod(lat, 10));
    if (chars >= 6) g += (char)('a' + (int)(std::fmod(lon, 2) * 12)), g += (char)('a' + (int)(std::fmod(lat, 1) * 24));
    return g;
}

std::string field(const char *name, const std::string &value) {
    return value.empty() ? std::string() : "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
}

struct Park {
    std::string ref;
    int entity = 0;
    double lat = 0, lon = 0;
    std::string state;  // US parks: the postal code
};

// The places a log's stations are in: the US counties (from the Map's own overlay) and the entities, with how often each shows.
struct World {
    std::vector<Entity> all;
    std::map<int, size_t> byDxcc;
    std::vector<adif::OverlayArea> counties;
    std::vector<std::pair<size_t, double>> qsoWeights, parkWeights;  // into all
    std::vector<Park> parks;
};

World &world() {
    static World w;
    if (!w.all.empty()) return w;
    w.all = entities();
    for (size_t i = 0; i < w.all.size(); ++i) w.byDxcc.emplace(w.all[i].dxcc, i);
    for (size_t i = 0; i < adif::overlayCount(adif::Overlay::UsCounties); ++i) w.counties.push_back(adif::overlayArea(adif::Overlay::UsCounties, i));
    // As a log from the US Midwest reads: many in North America and Europe, the rest worldwide (DXCC: weight).
    const std::vector<std::pair<int, double>> named = {{291, 36}, {1, 5},   {50, 1.5}, {230, 6},   {223, 4},   {248, 4},  {281, 3},
                                                       {227, 3},  {269, 2.5}, {54, 2.5}, {263, 1.5}, {339, 5},   {150, 2},  {108, 1.5},
                                                       {100, 0.7}, {462, 0.5}, {15, 1},  {318, 0.8}, {170, 0.5}, {324, 0.5}};
    std::set<int> listed;
    for (const auto &[dxcc, weight] : named)
        if (w.byDxcc.count(dxcc)) w.qsoWeights.emplace_back(w.byDxcc[dxcc], weight), listed.insert(dxcc);
    std::map<std::string, std::vector<size_t>> others;
    for (size_t i = 0; i < w.all.size(); ++i)
        if (!listed.count(w.all[i].dxcc)) others[w.all[i].cont].push_back(i);
    const std::map<std::string, double> rest = {{"NA", 2.5}, {"EU", 8.5}, {"AS", 3}, {"OC", 1.5}, {"SA", 1.5}, {"AF", 1.5}};
    for (const auto &[cont, weight] : rest)
        for (size_t i : others[cont]) w.qsoWeights.emplace_back(i, weight / (double)others[cont].size());
    // POTA's parks, as many as its list has (about 80,000): most in the US and Europe.
    const std::vector<std::pair<int, double>> parkNamed = {{291, 30}, {1, 6}, {230, 9}, {223, 5}, {227, 6}, {248, 5}, {281, 4},
                                                           {269, 4},  {339, 4}, {150, 4}, {108, 2}};
    for (const auto &[dxcc, weight] : parkNamed)
        if (w.byDxcc.count(dxcc)) w.parkWeights.emplace_back(w.byDxcc[dxcc], weight);
    for (size_t i = 0; i < w.all.size(); ++i)
        if (!std::count_if(parkNamed.begin(), parkNamed.end(), [&](const auto &p) { return p.first == w.all[i].dxcc; }))
            w.parkWeights.emplace_back(i, 21.0 / (double)w.all.size());
    return w;
}

// A place in an entity: a US county's (its label's point, a little apart), or about the entity's own.
void placeIn(Random &r, const Entity &e, double *lat, double *lon, std::string *state, std::string *county) {
    World &w = world();
    if (e.dxcc == 291 && !w.counties.empty()) {
        const adif::OverlayArea &c = w.counties[r.below(w.counties.size())];
        *lat = c.labelLat + r.between(-0.15, 0.15), *lon = c.labelLon + r.between(-0.15, 0.15);
        *state = c.name.substr(0, c.name.find(','));
        *county = c.name;
        return;
    }
    bool big = e.dxcc == 1 || e.dxcc == 15 || e.dxcc == 54 || e.dxcc == 150 || e.dxcc == 108 || e.dxcc == 318 || e.dxcc == 100;
    double spread = big ? 7 : 2;
    *lat = std::clamp(e.lat + r.between(-spread, spread) / 2, -85.0, 85.0), *lon = e.lon + r.between(-spread, spread);
    if (*lon > 180) *lon -= 360;
    if (*lon < -180) *lon += 360;
    state->clear(), county->clear();
}

std::string parkCode(int dxcc) {
    static const std::map<int, std::string> codes = {{291, "US"}, {1, "CA"},  {230, "DE"}, {223, "GB"}, {227, "FR"}, {248, "IT"},
                                                     {281, "ES"}, {269, "PL"}, {339, "JP"}, {150, "AU"}, {108, "BR"}};
    auto it = codes.find(dxcc);
    return it != codes.end() ? it->second : "E" + std::to_string(dxcc);
}

// POTA's park list, generated: `count` parks, 88% active, as POTA's all_parks_ext.csv writes them.
std::string parkList(size_t count) {
    World &w = world();
    Random r(20261121);
    std::map<std::string, int> numbered;
    std::string csv = "\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\n";
    w.parks.clear();
    for (size_t i = 0; i < count; ++i) {
        const Entity &e = w.all[w.parkWeights[r.weighted(w.parkWeights)].first];
        Park p;
        std::string county;
        placeIn(r, e, &p.lat, &p.lon, &p.state, &county);
        std::string code = parkCode(e.dxcc);
        char ref[32];
        std::snprintf(ref, sizeof ref, "%s-%04d", code.c_str(), ++numbered[code]);
        p.ref = ref, p.entity = e.dxcc;
        bool active = r.unit() < 0.88;
        char row[256];
        std::snprintf(row, sizeof row, "\"%s\",\"Bench Park %zu\",\"%d\",\"%d\",\"%s\",\"%.4f\",\"%.4f\",\"%s\"\n", ref, i + 1, active ? 1 : 0,
                      e.dxcc,
                      (code + "-" + (p.state.empty() ? "XX" : p.state)).c_str(), p.lat, p.lon, grid(p.lat, p.lon, 6).c_str());
        csv += row;
        w.parks.push_back(p);
    }
    return csv;
}

// A log of `count` QSOs from a station in EN52wa (and a second home, FN31pr; and activations from 20 parks, their own grids).
std::string makeLog(size_t count) {
    World &w = world();
    Random r(1000003 + count);
    const std::vector<std::pair<std::string, double>> bands = {{"20m", 30}, {"40m", 20}, {"15m", 12}, {"17m", 8}, {"10m", 8}, {"80m", 7},
                                                               {"30m", 5},  {"12m", 3},  {"6m", 3},   {"160m", 2}, {"60m", 1}, {"2m", 1}};
    const std::vector<std::pair<std::string, double>> modes = {{"FT8", 40}, {"CW", 25}, {"SSB", 25}, {"FT4", 5}, {"RTTY", 3}, {"PSK31", 2}};
    std::vector<size_t> usParks, activated;
    for (size_t i = 0; i < w.parks.size(); ++i)
        if (w.parks[i].entity == 291) usParks.push_back(i);
    for (int k = 0; k < 20 && !usParks.empty(); ++k) activated.push_back(usParks[r.below(usParks.size())]);
    std::string out = "Generated for the Map benchmark (tests/harness/MapBenchmark.mm): " + std::to_string(count) +
                      " QSOs, made up, from a fixed seed\n<ADIF_VER:5>3.1.7 <PROGRAMID:9>ADIFBENCH <EOH>\n";
    out.reserve(count * 260);
    const adif::AreaIndex &cq = adif::areaIndex(adif::Overlay::CqZones), &itu = adif::areaIndex(adif::Overlay::ItuZones);
    for (size_t i = 0; i < count; ++i) {
        double where = r.unit();
        std::string myGrid = "EN52wa", myPark, park;
        if (where >= 0.85 && where < 0.92) myGrid = "FN31pr";
        else if (where >= 0.92 && !activated.empty()) {
            const Park &p = w.parks[activated[r.below(activated.size())]];
            myGrid = grid(p.lat, p.lon, 6), myPark = p.ref;
        }
        const Entity *e = nullptr;
        double lat = 0, lon = 0;
        std::string state, county;
        if (r.unit() < 0.08 && !w.parks.empty()) {  // a station in a park, hunted
            const Park &p = w.parks[r.below(w.parks.size())];
            auto it = w.byDxcc.find(p.entity);
            if (it != w.byDxcc.end()) {
                e = &w.all[it->second], lat = p.lat + r.between(-0.01, 0.01), lon = p.lon + r.between(-0.01, 0.01), park = p.ref;
                state = p.state;
            }
        }
        if (!e) {
            e = &w.all[w.qsoWeights[r.weighted(w.qsoWeights)].first];
            placeIn(r, *e, &lat, &lon, &state, &county);
        }
        std::string call = e->prefix;
        if (!std::isdigit((unsigned char)call.back())) call += (char)('0' + r.below(10));
        for (size_t k = 0, n = 1 + r.below(3); k < n; ++k) call += (char)('A' + r.below(26));
        int year = 2012 + (int)r.below(15), month = 1 + (int)r.below(12), day = 1 + (int)r.below(28);
        char date[16], time[16];
        std::snprintf(date, sizeof date, "%04d%02d%02d", year, month, day);
        std::snprintf(time, sizeof time, "%02d%02d%02d", (int)r.below(24), (int)r.below(60), (int)r.below(60));
        std::string mode = modes[r.weighted(modes)].first, submode;
        if (mode == "FT4") mode = "MFSK", submode = "FT4";
        if (mode == "PSK31") mode = "PSK", submode = "PSK31";
        size_t zc = cq.at(lon, lat), zi = itu.at(lon, lat);
        std::string rec = field("CALL", call) + field("QSO_DATE", date) + field("TIME_ON", time) + field("BAND", bands[r.weighted(bands)].first) +
                          field("MODE", mode) + field("SUBMODE", submode) + field("GRIDSQUARE", grid(lat, lon, r.unit() < 0.6 ? 6 : 4)) +
                          field("MY_GRIDSQUARE", myGrid) + field("DXCC", std::to_string(e->dxcc)) +
                          field("CQZ", zc != adif::AreaIndex::npos ? cq.area(zc).name : std::to_string(e->cq)) +
                          field("ITUZ", zi != adif::AreaIndex::npos ? itu.area(zi).name : std::to_string(e->itu)) + field("STATE", state) +
                          field("CNTY", county) + field("POTA_REF", park) + field("MY_POTA_REF", myPark);
        double q = r.unit();
        if (q < 0.35) rec += field("LOTW_QSL_RCVD", "Y");
        else if (q < 0.45) rec += field("QSL_RCVD", "Y");
        else if (q < 0.55) rec += field("EQSL_QSL_RCVD", "Y");
        out += rec + "<EOR>\n";
    }
    return out;
}

// A few hundred spots, as Spothole sends them, in the last 20 minutes: stations where the log's are, a quarter of them POTA
// activators in the parks, each heard by one of a dozen skimmers in North America and Europe.
std::string spotsJson(long long now, size_t count) {
    World &w = world();
    Random r(4242);
    const std::vector<std::pair<std::string, double>> bands = {{"14025000 CW", 3}, {"14074000 FT8", 3}, {"7030000 CW", 2}, {"7185000 SSB", 2},
                                                               {"21074000 FT8", 2}, {"18100000 FT8", 1}, {"28074000 FT8", 1}, {"14250000 SSB", 2}};
    const struct {
        const char *call;
        double lat, lon;
    } skimmers[] = {{"W3LPL-#", 39.3, -76.6}, {"K9LC-#", 42.0, -88.9}, {"VE6WZ-#", 51.0, -114.1}, {"N6TV-#", 37.4, -121.9},
                    {"KM3T-#", 42.8, -71.6},  {"W4KAZ-#", 35.9, -80.2}, {"DK9IP-#", 48.6, 9.0},    {"G4ZFE-#", 51.3, -1.2},
                    {"OH6BG-#", 63.0, 22.6},  {"EA5WU-#", 39.5, -0.4},  {"JA1VDJ-#", 35.7, 139.7}, {"VK2GEL-#", -33.8, 151.0}};
    std::string j = "[";
    for (size_t i = 0; i < count; ++i) {
        const Entity *e = &w.all[w.qsoWeights[r.weighted(w.qsoWeights)].first];
        double lat = 0, lon = 0;
        std::string state, county, refs = "[]", acts = "[]", source = r.unit() < 0.6 ? "RBN" : "Cluster";
        placeIn(r, *e, &lat, &lon, &state, &county);
        if (r.unit() < 0.25 && !w.parks.empty()) {
            const Park &p = w.parks[r.below(w.parks.size())];
            if (auto it = w.byDxcc.find(p.entity); it != w.byDxcc.end()) {
                e = &w.all[it->second], lat = p.lat, lon = p.lon, source = "POTA", acts = "[\"POTA\"]";
                refs = "[{\"id\":\"" + p.ref + "\",\"activity\":\"POTA\",\"name\":\"Bench Park\",\"grid\":\"" + grid(p.lat, p.lon, 6) + "\"}]";
            }
        }
        std::string call = e->prefix;
        if (!std::isdigit((unsigned char)call.back())) call += (char)('0' + r.below(10));
        for (size_t k = 0, n = 2 + r.below(2); k < n; ++k) call += (char)('A' + r.below(26));
        std::string band = bands[r.weighted(bands)].first;
        const auto &sk = skimmers[r.below(sizeof skimmers / sizeof skimmers[0])];
        long long t = now - (long long)r.below(1200);
        char row[1024];
        std::snprintf(row, sizeof row,
                      "%s{\"id\":\"b%zu\",\"dx_call\":\"%s\",\"freq\":%s,\"mode\":\"%s\",\"time\":%lld,\"activities\":%s,\"activity_refs\":%s,"
                      "\"dx_grid\":\"%s\",\"dx_latitude\":%.4f,\"dx_longitude\":%.4f,\"dx_location_good\":true,\"de_call\":\"%s\","
                      "\"de_latitude\":%.2f,\"de_longitude\":%.2f,\"comment\":\"bench\",\"source\":\"%s\",\"received_time\":%lld}",
                      i ? "," : "", i, call.c_str(), band.substr(0, band.find(' ')).c_str(), band.substr(band.find(' ') + 1).c_str(), t, acts.c_str(),
                      refs.c_str(), grid(lat, lon, 6).c_str(), lat, lon, sk.call, sk.lat, sk.lon, source.c_str(), t + 5);
        j += row;
    }
    return j + "]";
}

std::string sha256(const std::string &bytes) {
    unsigned char d[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.data(), (CC_LONG)bytes.size(), d);
    char hex[2 * CC_SHA256_DIGEST_LENGTH + 1];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; ++i) std::snprintf(hex + 2 * i, 3, "%02x", d[i]);
    return hex;
}

constexpr size_t kParks = 80000;
constexpr size_t kSpots = 300;
constexpr const char *kHome = "EN52wa";

}  // namespace

void seedIni() {  // its station, before the plugin reads its settings; POTA's park list, as if downloaded
    std::string ini = std::string("stationGrid=") + kHome + "\nstationCall=W9BEN\n";
    [@(ini.c_str()) writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    std::string parks = parkList(kParks);
    [[NSData dataWithBytes:parks.data() length:parks.size()] writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint-pota-parks.csv"]
                                                              atomically:YES];
}

#pragma mark - Timing

namespace {

struct Interval {
    const char *name;
    uint64_t start, end;
};
std::vector<Interval> gIntervals;
std::vector<Interval> gRefills;  // the list's refills (fillViewList), kept across steps: when each landed
using HookFn = void (*)(const char *name, uint64_t start, uint64_t end);  // the Map's timing hook (Panels/Map/MapSignposts.h)
void timingHook(const char *name, uint64_t start, uint64_t end) {
    gIntervals.push_back({name, start, end});
    if (!std::strcmp(name, "fillViewList")) gRefills.push_back({name, start, end});
}

double ms(uint64_t ticks) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)ticks * tb.numer / tb.denom / 1e6;
}

std::string loadAverage() {
    struct loadavg la{};
    size_t len = sizeof la;
    if (sysctlbyname("vm.loadavg", &la, &len, nullptr, 0) != 0) return "?";
    char s[64];
    std::snprintf(s, sizeof s, "%.2f %.2f %.2f", (double)la.ldavg[0] / la.fscale, (double)la.ldavg[1] / la.fscale, (double)la.ldavg[2] / la.fscale);
    return s;
}

double quantile(std::vector<double> v, double q) {
    if (v.empty()) return NAN;
    std::sort(v.begin(), v.end());
    double at = q * (double)(v.size() - 1);
    size_t lo = (size_t)std::floor(at), hi = (size_t)std::ceil(at);
    return v[lo] + (v[hi] - v[lo]) * (at - (double)lo);
}

// One step's times: the event's handling, the display and the commit (ms), and each interval's, by name (display: in the display;
// "handler:" in the handling).
struct Step {
    double handler = 0, display = 0, commit = 0;
    bool drew = false;
    bool turned = false;  // the globe turned on the GPU (its turnStep interval), not drawn
    std::map<std::string, double> intervals;
    double total() const { return handler + display + commit; }
};

// A made event: a real one for what it carries (deltas, phases), at a point of the Map's window of our choosing. The view asks an
// event only for these.
}  // namespace
}  // namespace mapbenchmark

@interface ADIFBenchEvent : NSObject
@property NSPoint locationInWindow;
@property CGFloat magnification;
@property NSEventPhase phase, momentumPhase;
@property(strong) NSEvent *real;
@end
@implementation ADIFBenchEvent
- (id)forwardingTargetForSelector:(SEL)sel {
    return self.real;
}
@end

namespace mapbenchmark {
namespace {

using interactivemap::mapView;
using interactivemap::mapw;

NSEvent *dragEvent(int dx, int dy, CGPoint onScreen = CGPointMake(400, 400)) {
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, onScreen, kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

// A trackpad's two-finger scroll: pixel deltas, so precise, with its phase and its momentum's (CGEvent's fields: began 1, changed 2,
// ended 4; the momentum's began 1, changed 2, ended 3).
NSEvent *panEvent(int dx, int dy, int phase = 0, int momentum = 0) {
    CGEventRef e = CGEventCreateScrollWheelEvent2(nullptr, kCGScrollEventUnitPixel, 2, dy, dx, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, momentum);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

id wheelEvent(int lines, NSPoint at) {  // a mouse's wheel: lines, not precise
    CGEventRef e = CGEventCreateScrollWheelEvent2(nullptr, kCGScrollEventUnitLine, 1, lines, 0, 0);
    ADIFBenchEvent *b = [[ADIFBenchEvent alloc] init];
    b.real = [NSEvent eventWithCGEvent:e];
    b.locationInWindow = at;
    CFRelease(e);
    return b;
}

id pinchEvent(double magnification, NSPoint at, NSEventPhase phase = NSEventPhaseChanged) {  // AppKit makes no magnify events for
    ADIFBenchEvent *b = [[ADIFBenchEvent alloc] init];                                      // an app: one with what the view asks
    b.magnification = magnification;
    b.locationInWindow = at;
    b.phase = phase;
    return b;
}

NSEvent *keyEvent(unichar k, bool repeat, NSEventType type = NSEventTypeKeyDown) {  // an arrow key, pressed, held (repeat) or let go
    NSString *chars = [NSString stringWithCharacters:&k length:1];
    return [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:interactivemap::mapw.windowNumber
                             context:nil characters:chars charactersIgnoringModifiers:chars isARepeat:repeat keyCode:124];
}

// A window as large as asked, past the screen's edge: the map at the benchmark's size on a smaller screen. The benchmark's process
// only (AppKit's own constraint, replaced for every window here).
NSRect unconstrained(id, SEL, NSRect frame, NSScreen *) { return frame; }
void unconstrainWindows() {
    Method m = class_getInstanceMethod(NSWindow.class, @selector(constrainFrameRect:toScreen:));
    class_replaceMethod(NSWindow.class, @selector(constrainFrameRect:toScreen:), (IMP)unconstrained, method_getTypeEncoding(m));
}

NSPoint mapMiddle() {  // the middle of what the floating controls leave clear, in the window
    NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
    return [mapView convertPoint:NSMakePoint(NSMidX(clear), NSMidY(clear)) toView:nil];
}

Step timed(const std::function<void()> &handle) {
    Step s;
    gIntervals.clear();
    uint64_t t0, t1, t2, t3;
    @autoreleasepool {  // the step's own, let go after it (untimed), as the run loop lets go of its pool after each event
        t0 = mach_absolute_time();
        handle();
        t1 = mach_absolute_time();
        [mapView displayIfNeeded];
        t2 = mach_absolute_time();
        [NSClassFromString(@"CATransaction") flush];  // the layer tree committed, as the run loop would (QuartzCore, loaded by AppKit)
        t3 = mach_absolute_time();
    }
    s.handler = ms(t1 - t0), s.display = ms(t2 - t1), s.commit = ms(t3 - t2);
    for (const Interval &i : gIntervals) {
        bool shown = i.start >= t1 && i.end <= t2;
        s.intervals[(shown ? "" : "handler:") + std::string(i.name)] += ms(i.end - i.start);
        if (shown && !std::strcmp(i.name, "drawRect")) s.drew = true;
        if (!std::strcmp(i.name, "turnStep")) s.turned = true;
    }
    return s;
}

// The main thread's holds while the run loop runs between steps (and while the Map makes what a gesture needs): each stretch from the
// run loop's entry or waking to its going to sleep or leaving, the timers, the sources and Core Animation's commit in it. The steps'
// own handling, display and commit are timed apart (`timed`), outside the run loop.
struct Holds {
    bool on = false;
    uint64_t since = 0;
    double longest = 0;
    size_t count = 0, over50 = 0;
    void reset() { since = 0, longest = 0, count = 0, over50 = 0; }
};
Holds gHolds;
void holdBegins(CFRunLoopObserverRef, CFRunLoopActivity, void *) {
    if (gHolds.on) gHolds.since = mach_absolute_time();
}
void holdEnds(CFRunLoopObserverRef, CFRunLoopActivity, void *) {
    if (!gHolds.on || !gHolds.since) return;
    double d = ms(mach_absolute_time() - gHolds.since);
    gHolds.since = 0;
    ++gHolds.count;
    gHolds.longest = std::max(gHolds.longest, d);
    if (d > 50) ++gHolds.over50;
}
void watchHolds() {
    static bool made = false;
    if (made) return;
    made = true;
    // The start first of all the run loop's observers, the end last (after Core Animation's commit, which is one of them).
    CFRunLoopObserverRef begin = CFRunLoopObserverCreate(nullptr, kCFRunLoopEntry | kCFRunLoopAfterWaiting, true, LONG_MIN, holdBegins, nullptr);
    CFRunLoopObserverRef end = CFRunLoopObserverCreate(nullptr, kCFRunLoopBeforeWaiting | kCFRunLoopExit, true, LONG_MAX, holdEnds, nullptr);
    CFRunLoopAddObserver(CFRunLoopGetMain(), begin, kCFRunLoopCommonModes);
    CFRunLoopAddObserver(CFRunLoopGetMain(), end, kCFRunLoopCommonModes);
}

// The process's memory by the footprint tool's categories (its dirty column, MB; IOSurface holds the layers' backing stores, IOKit and
// IOAccelerator the GPU's textures), those of 1 MB or more (ADIFLINT_BENCH_FOOTPRINT).
std::map<std::string, double> footprintByCategory() {
    std::map<std::string, double> out;
    std::string cmd = "/usr/bin/footprint -f bytes " + std::to_string(getpid()) + " 2>/dev/null";
    FILE *p = popen(cmd.c_str(), "r");
    if (!p) return out;
    char line[512];
    while (fgets(line, sizeof line, p)) {
        unsigned long long dirty = 0, clean = 0, reclaimable = 0, regions = 0;
        char category[256] = {0};
        if (std::sscanf(line, " %llu B %llu B %llu B %llu %255[^\n]", &dirty, &clean, &reclaimable, &regions, category) == 5 && dirty >= 1048576 &&
            std::strcmp(category, "TOTAL") != 0)
            out[category] = (double)dirty / 1048576.0;
    }
    pclose(p);
    return out;
}

// The Map's own stores, as its test hooks give them ("name MB, name MB"): its picture layers' backing stores and the turn's textures.
std::map<std::string, double> storesOf(NSString *hook) {
    std::map<std::string, double> out;
    SEL sel = NSSelectorFromString(hook);
    if (![mapView respondsToSelector:sel]) return out;
    NSString *said = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, sel);
    for (NSString *item in [said componentsSeparatedByString:@", "]) {
        NSRange space = [item rangeOfString:@" " options:NSBackwardsSearch];
        if (space.location == NSNotFound) continue;
        out[[item substringToIndex:space.location].UTF8String] = [item substringFromIndex:space.location + 1].doubleValue;
    }
    return out;
}

void showView(double lon, double lat, double zoom) {
    SEL sel = NSSelectorFromString(@"showLon:lat:zoom:");
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
    inv.target = mapView;
    inv.selector = sel;
    [inv setArgument:&lon atIndex:2];
    [inv setArgument:&lat atIndex:3];
    [inv setArgument:&zoom atIndex:4];
    [inv invoke];
}

NSButton *box(NSString *ident) { return (NSButton *)viewWithIdentifier(mapw.contentView, ident); }
void setOn(NSString *ident, bool on) {
    if (NSButton *b = box(ident); b && (b.state == NSControlStateValueOn) != on) interactivemap::setBox(b, on);
}

// The layers: what a new user sees, and each of the heavy ones (on the default, alone, or all together).
const std::vector<std::pair<std::string, std::vector<NSString *>>> &heavyLayers() {
    static const std::vector<std::pair<std::string, std::vector<NSString *>>> all = {
        {"paths", {@"map.lines"}},
        {"grid", {@"map.overlay.grid"}},
        {"cq", {@"map.show.cq", @"map.overlay.cq"}},
        {"itu", {@"map.show.itu", @"map.overlay.itu"}},
        {"states", {@"map.show.states", @"map.overlay.states"}},
        {"counties", {@"map.show.counties", @"map.overlay.counties"}},
        {"parks", {@"map.overlay.pota"}},
        {"terrain", {@"map.terrain"}},
        {"cities", {@"map.overlay.cities"}},
        {"spots", {@"map.show.spots", @"map.overlay.spots"}},
    };
    return all;
}

// "default", "heavy", or a heavy layer's name alone on the default; the hover set's: "contacts" (the default with the Contacts box),
// "counties-plain" (counties, the worked squares off, so the pointer finds the county).
void layers(const std::string &set) {
    static const bool noSpots = getenv("ADIFLINT_BENCH_NO_SPOTS") != nullptr;
    for (const auto &[name, idents] : heavyLayers())
        for (NSString *ident : idents)
            setOn(ident, !(noSpots && name == "spots") && (set == "heavy" || set == name || (name == "counties" && set == "counties-plain")));
    setOn(@"map.contacts", set == "contacts");
    setOn(@"map.show.grid", set != "counties-plain");  // the worked squares
    if (set == "heavy" || set == "terrain") {
        NSPopUpButton *strength = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.terrain.strength");
        if (strength.indexOfSelectedItem != 1) {
            [strength selectItemAtIndex:1];
            [strength sendAction:strength.action to:strength.target];
        }
    }
}

void palette(bool night) {
    NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
    NSInteger want = night ? 4 : 0;
    if (bar.selectedSegment == want) return;
    bar.selectedSegment = want;
    [bar sendAction:bar.action to:bar.target];
}

void projection(const std::string &p) {
    NSPopUpButton *proj = interactivemap::proj;
    NSInteger i = p == "equirect" ? 0 : p == "mercator" ? 1 : p == "equalearth" ? 2 : 3;
    if (proj.indexOfSelectedItem == i) return;
    [proj selectItemAtIndex:i];
    [proj sendAction:proj.action to:proj.target];
}

struct Scenario {
    std::string set, layers, projection, gesture;
    double zoom = 1;
    bool night = false;
    std::string name(size_t qsos) const {
        char z[16];
        std::snprintf(z, sizeof z, "%gx", zoom);
        return std::to_string(qsos / 1000) + "k/" + set + "/" + layers + "/" + projection + "/" + z + "/" + (night ? "night" : "day") + "/" + gesture;
    }
};

// A gesture, with an end of its own (not hover, a key pressed once, the spots' tick or a setting).
bool gesture(const Scenario &s) {
    return s.gesture == "drag" || s.gesture == "halfdrag" || s.gesture == "pan" || s.gesture == "pinch" || s.gesture == "wheel" ||
           s.gesture == "keys" || s.gesture == "pinchin" || s.gesture == "pinchout";
}

// The place at the middle of the map view (on the globe, where it is turned), and how far apart two places are (degrees of arc).
void middlePlace(double *lon, double *lat) {
    NSPoint m = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
    *lon = *lat = NAN;
    ((BOOL (*)(id, SEL, NSPoint, double *, double *))objc_msgSend)(mapView, NSSelectorFromString(@"lonLatAt:lon:lat:"), m, lon, lat);
}
double arc(double lon1, double lat1, double lon2, double lat2) {
    double r = M_PI / 180, c = std::sin(lat1 * r) * std::sin(lat2 * r) + std::cos(lat1 * r) * std::cos(lat2 * r) * std::cos((lon2 - lon1) * r);
    return std::acos(std::clamp(c, -1.0, 1.0)) / r;
}

// Where each zoom looks: the world; the eastern US and the Atlantic; around home (Map Detail from 12x); the globe out past 1x, home
// (a build whose globe stops at 1x shows it at 1x).
void place(const Scenario &s) {
    bool globe = s.projection == "globe";
    if (s.zoom == 1) [findButton(mapw.contentView, @"World") performClick:nil];
    else if (globe) showView(-88.1, 42.0, s.zoom);
    else if (s.zoom <= 4) showView(-80, 42, s.zoom);
    else showView(-88.1, 42.0, s.zoom);
}

struct Result {
    Scenario scenario;
    std::string name, load;
    std::vector<Step> steps;
    Step end;                // the gesture's own end (its event handled, the frame it draws, committed); none for a wheel's
    bool ended = false;      // an end was timed (an event, or the quiet time's frame)
    double endLatency = NAN;  // from the last step's commit to the end's frame committed, ms (a quiet time's wait included)
    double refillAt = NAN;    // when the list's refill began: ms after the end's commit (negative: during the gesture)
    size_t refillsDuring = 0;  // refills that began between the first step and the end
    std::string endPictures;  // ADIFLINT_BENCH_PICTURES: whether the end's pictures are those drawn with nothing kept
    double refill = NAN;  // the list's refill after the steps (fillViewList), ms
    size_t drew = 0;
    std::string hovered;  // the hover set: what the pointer is on, as the Map's hover line says
    std::string caches;   // ADIFLINT_BENCH_CACHES: what the Map keeps after the scenario
    double footprint = NAN;  // the process's memory after the scenario (phys_footprint, MB: its layers' backing stores among it)
    size_t turned = 0;         // steps the globe's turn showed (not drawn)
    double turnedUntil = NAN;  // the globe: degrees its middle turned before the first step drawn (all of them: none drawn)
    double degrees = NAN;      // and in all
    double holdLongest = NAN;  // the main thread's longest hold between the steps (or, "making", while the pictures were made), ms
    size_t holdsOver50 = 0;
    double made = NAN;  // "making": from the globe chosen until its pictures are made, ms
    std::map<std::string, double> memory;  // ADIFLINT_BENCH_FOOTPRINT: "fp:" the footprint tool's categories, "store:" the Map's own, MB
    // "sharp": the turned frame (its last step's, as shown) against the sharp one at its end: the share of pixels more than 8, 32 and 64
    // levels apart (the largest of the red, green and blue differences), % of all, and that difference's mean; whether the last step
    // was turned (the turn shown); the two pictures, for the map of where they differ.
    double apart8 = NAN, apart32 = NAN, apart64 = NAN, apartMean = NAN;
    bool lastTurned = false;
    NSData *turnedPicture = nil, *sharpPicture = nil;  // let go once the worst of their kind is chosen (two are some 40 MB)
    size_t pictureWidth = 0;
};

// Two of the window server's pictures of the map view (mapShown's: 8 bits RGBA, rows from the top) compared pixel by pixel: the largest
// of the red, green and blue differences, counted past 8, 32 and 64 levels (% of the pixels) and its mean. NO when they can't be.
bool picturesApart(NSData *a, NSData *b, Result &r) {
    if (!a.length || a.length != b.length) return false;
    const uint8_t *x = (const uint8_t *)a.bytes, *y = (const uint8_t *)b.bytes;
    size_t n = a.length / 4, past8 = 0, past32 = 0, past64 = 0;
    double sum = 0;
    for (size_t i = 0; i < n; ++i) {
        int m = 0;
        for (int c = 0; c < 3; ++c) m = std::max(m, std::abs((int)x[i * 4 + c] - (int)y[i * 4 + c]));
        past8 += m > 8, past32 += m > 32, past64 += m > 64;
        sum += m;
    }
    r.apart8 = 100.0 * (double)past8 / (double)n, r.apart32 = 100.0 * (double)past32 / (double)n, r.apart64 = 100.0 * (double)past64 / (double)n;
    r.apartMean = sum / (double)n;
    return true;
}

// Where two such pictures differ, as a PNG: the second dimmed to a quarter, pixels more than 32 levels apart red, more than 8 yellow.
void writeApartMap(NSData *a, NSData *b, size_t width, const std::string &path) {
    if (!a.length || a.length != b.length || !width) return;
    size_t n = a.length / 4, height = n / width;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                                    pixelsWide:(NSInteger)width
                                                                    pixelsHigh:(NSInteger)height
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:(NSInteger)(width * 4)
                                                                  bitsPerPixel:32];
    const uint8_t *x = (const uint8_t *)a.bytes, *y = (const uint8_t *)b.bytes;
    uint8_t *out = rep.bitmapData;
    for (size_t i = 0; i < width * height; ++i) {
        int m = 0;
        for (int c = 0; c < 3; ++c) m = std::max(m, std::abs((int)x[i * 4 + c] - (int)y[i * 4 + c]));
        uint8_t *p = out + i * 4;
        if (m > 32) p[0] = 255, p[1] = 0, p[2] = 0;
        else if (m > 8) p[0] = 255, p[1] = 220, p[2] = 0;
        else
            for (int c = 0; c < 3; ++c) p[c] = y[i * 4 + c] / 4;
        p[3] = 255;
    }
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(path.c_str()) atomically:YES];
}

// The hover set's place for the pointer: the first point, on a grid over what the controls leave clear, where the Map's hover line
// says it is on what `wanted` names ("contact", "area", "park").
NSPoint hoverTarget(const std::string &wanted, std::string *said) {
    NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
    NSTextField *line = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.hover");
    for (int j = 1; j < 24; ++j)
        for (int i = 1; i < 36; ++i) {
            NSPoint inView = NSMakePoint(NSMinX(clear) + NSWidth(clear) * i / 36, NSMinY(clear) + NSHeight(clear) * j / 24);
            NSPoint at = [mapView convertPoint:inView toView:nil];
            [mapView mouseMoved:interactivemap::mouse(NSEventTypeMouseMoved, at, 0)];
            std::string text = line.stringValue.UTF8String ?: "";
            bool on = wanted == "contact" ? text.find("(from ") != std::string::npos
                      : wanted == "area"  ? text.find("by CNTY") != std::string::npos
                                          : text.rfind("POTA ", 0) == 0;
            if (on) return *said = text, at;
        }
    *said = "(not found)";
    return NSMakePoint(NAN, NAN);
}

// The set "making": the globe chosen from a flat map (Mercator, its layers on), its first frame drawn at once (the scenario's one
// step), then the run loop run until the turn's pictures are made, as a person looks at the globe after choosing it: how long that
// took, and the main thread's longest hold meanwhile.
Result making(const Scenario &s, Result r) {
    SEL behind = NSSelectorFromString(@"gesturePartsBehind");
    if (![mapView respondsToSelector:behind]) return r;
    projection("mercator");
    palette(s.night);
    layers(s.layers);
    Scenario flat = s;
    flat.projection = "mercator", flat.zoom = 1;
    place(flat);
    pump(0.6);  // the flat map drawn, and the globe's pictures let go of (a moment after it is drawn)
    ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"turnTilesForTests"));  // its times since, cleared
    r.steps.push_back(timed([&] {
        projection("globe");
        place(s);
    }));
    gHolds.reset();
    gHolds.on = true;
    uint64_t t0 = mach_absolute_time();
    pump(0.35);  // the making begins a moment after the frame
    bool made = waitUntil([&] { return !((BOOL (*)(id, SEL))objc_msgSend)(mapView, behind); }, 90);
    r.made = ms(mach_absolute_time() - t0);
    gHolds.on = false;
    r.holdLongest = gHolds.longest, r.holdsOver50 = gHolds.over50;
    NSString *tiles = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"turnTilesForTests"));
    char said[160];
    std::snprintf(said, sizeof said, "%s in %.0f ms; holds %zu, the longest %.1f ms, %zu over 50 ms; ", made ? "made" : "NOT MADE", r.made,
                  gHolds.count, gHolds.longest, gHolds.over50);
    r.caches = said + std::string(tiles.UTF8String);
    return r;
}

// A field of New QSO's as after a key typed in it.
void typed(NSString *field, NSString *value) {
    NSTextField *f = qsoControl(qsoWindow(), field);
    f.stringValue = value;
    if (f) [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:f];
}

// New QSO open on the log, with a made-up contact in it; its call's lookup (country data) in, and its check run.
void contactInHand() {
    run("New QSO...");
    typed(@"CALL", @"W0TEST"), typed(@"GRIDSQUARE", @"DM79ms");
    pump(1);
}

// The call in New QSO after `i` keys: made-up calls, a letter more each key, one after the other.
NSString *callAfter(int i) {
    static NSArray<NSString *> *const calls = @[ @"W0TEST", @"DL2XYZ", @"JA1XYZ", @"VK3XYZ" ];
    return [calls[(NSUInteger)(i / 6) % calls.count] substringToIndex:(NSUInteger)(i % 6) + 1];
}

Result runScenario(const Scenario &s, size_t qsos, int stepsWanted) {
    Result r;
    r.scenario = s, r.name = s.name(qsos), r.load = loadAverage();
    watchHolds();
    if (s.gesture == "making") return making(s, r);
    projection(s.projection);
    palette(s.night);
    layers(s.layers);
    if (s.layers == "heavy" || s.layers == "spots") {  // the feeds' first answer (the fixtures), once
        static bool came = false;
        NSSegmentedControl *tabs = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        auto spotsListed = [&] {
            NSString *tab = [tabs labelForSegment:3];
            return [tab hasPrefix:@"Spots ("] && ![tab isEqualToString:@"Spots (0)"];
        };
        if (!came) came = waitUntil(spotsListed, 10);
    }
    place(s);
    // The list's refill and anything the changes queued; and what the Map makes ahead for a gesture once it has been still a moment
    // (the globe's turn's pictures: begun 0.3 s after it draws, drawn a slice at a time), as a person looks at the map before dragging
    // it: until they are made (the time it took, and the longest slice's tile, in the results' notes).
    pump(0.6);
    if (SEL behind = NSSelectorFromString(@"gesturePartsBehind"); [mapView respondsToSelector:behind] && s.gesture != "texture") {
        uint64_t t0 = mach_absolute_time();
        bool made = waitUntil([&] { return !((BOOL (*)(id, SEL))objc_msgSend)(mapView, behind); }, 30);
        NSString *tiles = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"turnTilesForTests"));
        if (s.projection == "globe")
            r.caches = std::string(made ? "made ahead " : "NOT MADE in ") + std::to_string((long)std::lround(ms(mach_absolute_time() - t0) + 600)) + " ms after the view's frame; " +
                       tiles.UTF8String;
    }
    auto pointerAway = [] {  // nothing under the pointer: a build that works hover out when a gesture ends lights what is there
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:mapMiddle() modifierFlags:0 timestamp:0
                                                 windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
    };
    if (s.gesture.rfind("hover-", 0) == 0) hoverTarget(s.gesture.substr(6), &r.hovered);
    else pointerAway();
    if (s.gesture == "texture") {  // the set "texture": the turn's pictures made now, every tile at once, at each zoom
        SEL make = NSSelectorFromString(@"makeTurnForTests");
        if (![mapView respondsToSelector:make]) return r;
        std::stringstream ss(getenv("ADIFLINT_BENCH_TEXTURE_ZOOMS") ?: "0.25,1,2,4");
        for (std::string x; std::getline(ss, x, ',');) {
            double z = std::atof(x.c_str());
            Scenario at = s;
            at.zoom = z;
            place(at);
            pump(0.1);
            NSString *said = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, make);
            NSString *turn = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"turnForTests"));
            r.caches += (r.caches.empty() ? "" : " | ") + x + "x: " + std::string(said.UTF8String) + " (" + turn.UTF8String + ")";
            std::printf("%s %gx %s (%s)\n", r.name.c_str(), z, said.UTF8String, turn.UTF8String);
            std::fflush(stdout);
        }
        return r;
    }
    // The set "sharp" shows the surface alone (the marks, hover, its ring and the chrome hidden) for its two pictures.
    std::vector<NSView *> hiddenForSharp;
    if (s.set == "sharp")
        for (NSString *ident : @[ @"map.marksmove", @"map.layer.hover", @"map.layer.chrome", @"map.hoverrings" ])
            if (NSView *v = viewWithIdentifier(mapView, ident); v && !v.hidden) v.hidden = YES, hiddenForSharp.push_back(v);
    // The settled picture of the scenario's view, before its steps, as drawn, for comparing two builds (ADIFLINT_BENCH_PICTURES:
    // a folder; raw RGBA bytes).
    if (const char *dir = getenv("ADIFLINT_BENCH_PICTURES")) {
        NSBitmapImageRep *rep = drawnImage(mapView, mapw.backingScaleFactor);
        std::string file = r.name;
        std::replace(file.begin(), file.end(), '/', '_');
        std::ofstream(std::string(dir) + "/" + file + ".rgba", std::ios::binary)
            .write((const char *)rep.bitmapData, (std::streamsize)(rep.bytesPerRow * rep.pixelsHigh));
        // And, ADIFLINT_BENCH_SHOWN=1, as the window server shows it (NAME.shown.rgba): what Core Animation composites, filters and all,
        // which a picture drawn through a parent can't show.
        if (getenv("ADIFLINT_BENCH_SHOWN")) {
            [mapView displayIfNeeded];
            [NSClassFromString(@"CATransaction") flush];
            NSData *shown = interactivemap::mapShown();
            std::ofstream(std::string(dir) + "/" + file + ".shown.rgba", std::ios::binary).write((const char *)shown.bytes, (std::streamsize)shown.length);
        }
    }
    NSPoint mid = mapMiddle();
    bool globe = s.projection == "globe";
    // The map's middle on the screen, in Quartz's global points (the main display's top left at 0, 0, y down).
    NSPoint midOnScreen = [mapw convertPointToScreen:mid];
    CGPoint middleOnScreen = CGPointMake(midOnScreen.x, NSMaxY(NSScreen.screens.firstObject.frame) - midOnScreen.y);
    // Each step's event. Drags, pans and keys go one way for half the steps, then back (the set "ends": one way, so that its end
    // is a view away from where the steps began); zooms in for a few, then out, staying near the scenario's zoom; hover crosses the
    // eastern US and back.
    NSPoint from = interactivemap::pointFor(globe ? -100 : -95, 33), to = interactivemap::pointFor(globe ? -75 : -70, 46);
    int half = stepsWanted / 2, fingers = stepsWanted * 2 / 3;  // steps there, then back; a pan's fingers, then its momentum
    auto step = [&](int i) -> std::function<void()> {
        int sign = i < half || s.set == "ends" || s.set == "sharp" || s.set == "reach" ? 1 : -1;
        // (The set "sharp" drags from the map's middle, as a hand grabs the globe; the others from a fixed place on the screen.)
        if (s.gesture == "drag") return [=] { [mapView mouseDragged:dragEvent(8 * sign, 3 * sign, s.set == "sharp" ? middleOnScreen : CGPointMake(400, 400))]; };
        // A drag half way round the globe: east, 8 points a step, the pointer at the disc's middle (a degree a step at 1x; a made event
        // there, the map's middle being off the screen when the window is larger than it).
        if (s.gesture == "halfdrag")
            return [=] {
                ADIFBenchEvent *e = [[ADIFBenchEvent alloc] init];
                e.real = dragEvent(8, 0);
                e.locationInWindow = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
                [mapView mouseDragged:(NSEvent *)e];
            };
        if (s.gesture == "pan") {  // fingers down (began, then changed), lifted (ended), then the momentum (began, changed)
            int phase = i == 0 ? 1 : i < fingers ? 2 : i == fingers ? 4 : 0, momentum = i <= fingers ? 0 : i == fingers + 1 ? 1 : 2;
            int dx = i == fingers ? 0 : -8 * sign, dy = i == fingers ? 0 : -3 * sign;
            return [=] { [mapView scrollWheel:panEvent(dx, dy, phase, momentum)]; };
        }
        if (s.gesture == "pinch")
            return [=] { [(id)mapView magnifyWithEvent:pinchEvent((i / 3) % 2 == 0 ? 0.04 : -0.0385, mid, i == 0 ? NSEventPhaseBegan : NSEventPhaseChanged)]; };
        // A large pinch: in, 60 steps of 4% (10.5 times), or out, 60 of 6% (to a fortieth: the floor stops it).
        if (s.gesture == "pinchin" || s.gesture == "pinchout")
            return [=] {
                [(id)mapView magnifyWithEvent:pinchEvent(s.gesture == "pinchin" ? 0.04 : -0.06, mid, i == 0 ? NSEventPhaseBegan : NSEventPhaseChanged)];
            };
        if (s.gesture == "wheel") return [=] { [(id)mapView scrollWheel:wheelEvent((i / 3) % 2 == 0 ? 1 : -1, mid)]; };
        if (s.gesture == "keys") return [=] { [mapView keyDown:keyEvent(sign > 0 ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey, true)]; };
        // The frames that aren't a gesture's: a key pressed once (a single step, drawn at once: the frame a gesture's end draws, here
        // for a pan), the spots' tick (their ages and the feeds' changes, as Live's minute does), a setting changed (POTA's labels on
        // and off, as its box in the sidebar does).
        if (s.gesture == "press")
            return [=] {
                unichar k = i % 2 == 0 ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey;
                [mapView keyDown:keyEvent(k, false)];
                [mapView keyUp:keyEvent(k, false, NSEventTypeKeyUp)];
            };
        if (s.gesture == "tick") return [] { [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFSpotsChanged" object:nil]; };
        if (s.gesture == "type") return [=] { typed(@"CALL", callAfter(i)); };
        if (s.gesture == "setting") return [=] { interactivemap::setBox(box(@"map.labels.pota"), i % 2 == 1); };
        // hover (the hover set's too: its picture is taken on its target, before the steps)
        double t = i < half ? (double)i / half : (double)(2 * half - i) / half;
        NSPoint at = NSMakePoint(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t);
        return [=] { [mapView mouseMoved:interactivemap::mouse(NSEventTypeMouseMoved, at, 0)]; };
    };
    if (s.gesture == "hover") step(0)();
    if (s.gesture == "keys") {  // the key's first press (drawn at once, as a single step), before its repeats
        [mapView keyDown:keyEvent(NSRightArrowFunctionKey, false)];
        [mapView displayIfNeeded];
    }
    // The warm-up frame. A scenario whose frame takes longer than 0.4 s runs a third of the steps, longer than 2 s a twelfth (such
    // frames vary little, and 60 of them would take minutes).
    Step warm = timed([] { mapView.needsDisplay = YES; });
    // The view each time the map is drawn: the picture shown at the end must be the one drawn for the view then (a build that draws
    // at the end, or at every step, or a gesture back where it began: nothing to draw).
    struct View {
        double lon = NAN, lat = NAN, zoom = NAN;
        bool operator==(const View &o) const { return lon == o.lon && lat == o.lat && zoom == o.zoom; }
    };
    auto viewNow = [] {
        View v;
        ((BOOL (*)(id, SEL, double *, double *, double *))objc_msgSend)(mapView, NSSelectorFromString(@"viewLon:lat:zoom:"), &v.lon, &v.lat, &v.zoom);
        return v;
    };
    View drawnAt = viewNow();
    int steps = warm.total() > 2000 ? std::max(2, stepsWanted / 12) : warm.total() > 400 ? std::max(2, stepsWanted / 3) : stepsWanted;
    if (s.set == "pinch" || s.set == "reach") steps = stepsWanted;  // a large pinch is all of its steps, however long a frame
    if (s.gesture == "halfdrag") steps = 400;  // as many as turn the globe's middle 180 degrees (below), 400 at most
    half = steps / 2, fingers = steps * 2 / 3;
    static const double gap = getenv("ADIFLINT_BENCH_GAP") ? std::atof(getenv("ADIFLINT_BENCH_GAP")) : 0;
    // A held key's repeats come at the key repeat's interval (System Settings' Key repeat rate: NSEvent's keyRepeatInterval), the set
    // "reach"'s; ADIFLINT_BENCH_KEY_GAP to choose another.
    static const double keyGap = getenv("ADIFLINT_BENCH_KEY_GAP") ? std::atof(getenv("ADIFLINT_BENCH_KEY_GAP")) : NSEvent.keyRepeatInterval;
    double stepGap = s.set == "reach" && s.gesture == "keys" ? keyGap : gap;
    if (stepGap > 0) pump(stepGap);  // what the view's setting up queued (the list's refill among it) lands before the first step
    gRefills.clear();
    std::string turnDuring;  // the set "sharp": the turn's state at its last step
    double lon0 = NAN, lat0 = NAN;
    middlePlace(&lon0, &lat0);
    r.degrees = 0;
    gHolds.reset();
    gHolds.on = true;
    uint64_t first = mach_absolute_time();
    for (int i = 0; i < steps; ++i) {
        if (stepGap > 0 && i > 0) pump(stepGap);  // a frame on its own, as the one after a gesture ends, not one of a run of frames
        Step st = timed(step(i));
        r.drew += st.drew;
        r.turned += st.turned;
        if (st.drew) drawnAt = viewNow();
        if (st.drew && std::isnan(r.turnedUntil)) r.turnedUntil = r.degrees;
        double lon1, lat1;
        middlePlace(&lon1, &lat1);
        if (std::isfinite(lon0) && std::isfinite(lon1)) r.degrees += arc(lon0, lat0, lon1, lat1);
        lon0 = lon1, lat0 = lat1;
        r.steps.push_back(st);
        if (s.gesture == "halfdrag" && r.degrees >= 180) steps = i + 1;  // half way round: the last step
        // Part-way through a gesture whose end is its own event (a drag, a pan's fingers, a pinch), what the window server shows
        // (NAME.during.rgba, the map view's pixels, 8 bits RGBA): the moved or turned picture, which no picture drawn through a
        // parent can show (the globe's turn is the GPU's). The set "sharp" keeps its last step's always, to compare with its end's.
        const char *dir = getenv("ADIFLINT_BENCH_PICTURES");
        if ((s.set == "sharp" ? i == steps - 1 : dir && i == steps / 2) &&
            (s.gesture == "drag" || s.gesture.rfind("pinch", 0) == 0 || (s.gesture == "pan" && i < fingers))) {
            std::string file = r.name;
            std::replace(file.begin(), file.end(), '/', '_');
            NSData *during = interactivemap::mapShown();
            if (dir)
                std::ofstream(std::string(dir) + "/" + file + ".during.rgba", std::ios::binary).write((const char *)during.bytes, (std::streamsize)during.length);
            if (s.set == "sharp") {
                r.turnedPicture = during;
                if (SEL turnSel = NSSelectorFromString(@"turnForTests"); [mapView respondsToSelector:turnSel])
                    turnDuring = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, turnSel).UTF8String;
                r.lastTurned = turnDuring.rfind("shown 1", 0) == 0;
            }
        }
    }
    // The gesture's own end, as a person's: an event timed as a step, or (a wheel) its quiet time, the run loop run until its frame is
    // drawn, then committed. A build that draws every step draws nothing more, or (a pan's momentum's end) once more.
    uint64_t last = mach_absolute_time(), endCommitted = last;
    if (gesture(s)) {
        std::function<void()> endEvent;
        if (s.gesture == "drag" || s.gesture == "halfdrag") endEvent = [=] { [mapView mouseUp:interactivemap::mouse(NSEventTypeLeftMouseUp, mid, 1)]; };
        if (s.gesture == "pan") endEvent = [] { [mapView scrollWheel:panEvent(0, 0, 0, 3)]; };
        if (s.gesture.rfind("pinch", 0) == 0) endEvent = [=] { [(id)mapView magnifyWithEvent:pinchEvent(0, mid, NSEventPhaseEnded)]; };
        if (s.gesture == "keys") endEvent = [] { [mapView keyUp:keyEvent(NSRightArrowFunctionKey, false, NSEventTypeKeyUp)]; };
        if (endEvent) {
            r.end = timed(endEvent);
            r.ended = true;
            endCommitted = mach_absolute_time();
        } else {  // the quiet time: the run loop's turns until a frame is drawn and committed (none in half a second: nothing to draw)
            gIntervals.clear();
            auto drawn = [] () -> const Interval * {
                for (const Interval &i : gIntervals)
                    if (!std::strcmp(i.name, "drawRect")) return &i;
                return nullptr;
            };
            uint64_t limit = last + (uint64_t)(500 / ms(1));
            while (!drawn() && mach_absolute_time() < limit) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.001, true);
            if (const Interval *d = drawn()) {  // drawn and committed in the same turn of the run loop
                endCommitted = mach_absolute_time();
                [NSClassFromString(@"CATransaction") flush];
                for (const Interval &i : gIntervals)
                    if (!std::strcmp(i.name, "gestureEnd")) r.end.handler += ms(i.end - i.start);
                r.end.display = ms(d->end - d->start), r.end.commit = ms(endCommitted - d->end), r.end.drew = true;
                r.ended = true;
            }
        }
        if (r.ended) r.endLatency = ms(endCommitted - last);
        if (r.end.drew) drawnAt = viewNow();
    }
    gHolds.on = false;
    r.holdLongest = gHolds.longest, r.holdsOver50 = gHolds.over50;
    if (std::isnan(r.turnedUntil) && r.turned) r.turnedUntil = r.degrees;  // none drawn: turned all the way
    bool shownAtView = drawnAt == viewNow();
    // The list's refill, queued by the steps' view changes (a sixth of a second after the first, or after the gesture's end), and
    // when it began.
    waitUntil([] { return !gRefills.empty() && gRefills.back().start > 0; }, 2);
    pump(0.05);
    for (const Interval &i : gRefills) {
        if (i.start < first) continue;  // queued by the view's setting up, before the gesture
        r.refill = (std::isnan(r.refill) ? 0 : r.refill) + ms(i.end - i.start);
        if (i.start < last) ++r.refillsDuring;
        if (std::isnan(r.refillAt)) r.refillAt = i.start >= endCommitted ? ms(i.start - endCommitted) : -ms(endCommitted - i.start);
    }
    if (s.set == "sharp") {  // the sharp frame there, as shown, against the turned one
        pointerAway();  // nothing lit where the drag ended (hover's layer and ring are shown again by what they show)
        for (NSView *v : hiddenForSharp) v.hidden = YES;
        [mapView displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        std::string file = r.name;
        std::replace(file.begin(), file.end(), '/', '_');
        NSData *shown = interactivemap::mapShown();
        r.sharpPicture = shown;
        r.pictureWidth = (size_t)std::lround(NSWidth(mapView.bounds) * mapw.backingScaleFactor);  // as mapShown cuts it
        picturesApart(r.turnedPicture, shown, r);
        if (const char *dir = getenv("ADIFLINT_BENCH_PICTURES")) {
            std::ofstream(std::string(dir) + "/" + file + ".sharp.rgba", std::ios::binary).write((const char *)shown.bytes, (std::streamsize)shown.length);
            NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
            SEL turnSel = NSSelectorFromString(@"turnForTests");
            NSString *turn = [mapView respondsToSelector:turnSel] ? ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, turnSel) : @"";
            std::ofstream(std::string(dir) + "/" + file + ".txt") << "clear " << NSMinX(clear) << " " << NSMinY(clear) << " " << NSWidth(clear) << " "
                                                                  << NSHeight(clear) << "\nbounds " << NSWidth(mapView.bounds) << " "
                                                                  << NSHeight(mapView.bounds) << "\nscale " << mapw.backingScaleFactor
                                                                  << "\nturn " << turn.UTF8String << "\nduring " << turnDuring << "\n";
        }
        for (NSView *v : hiddenForSharp) v.hidden = NO;
        return r;
    }
    for (NSView *v : hiddenForSharp) v.hidden = NO;
    // The end's pictures: the one drawn, against the same with nothing kept, and whether the one shown is it.
    if (const char *dir = getenv("ADIFLINT_BENCH_PICTURES"); dir && gesture(s)) {
        pointerAway();  // as two builds compare: hover worked out at the end (mine) or not (before), taken away
        NSBitmapImageRep *rep = drawnImage(mapView, mapw.backingScaleFactor);
        std::string file = r.name;
        std::replace(file.begin(), file.end(), '/', '_');
        NSData *kept = [NSData dataWithBytes:rep.bitmapData length:(NSUInteger)(rep.bytesPerRow * rep.pixelsHigh)];
        std::ofstream(std::string(dir) + "/" + file + ".end.rgba", std::ios::binary).write((const char *)kept.bytes, (std::streamsize)kept.length);
        // The picture shown: the layers' last drawings (none left marked), back in place (its frame the view's, its layer's
        // transform none; a build without them: no moved picture, so shown as drawn). renderInContext: can't read it: it draws an AppKit view again.
        [mapView displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        NSView *frame = viewWithIdentifier(mapView, @"map.pictureframe"), *move = viewWithIdentifier(mapView, @"map.picturemove");
        NSView *marks = viewWithIdentifier(mapView, @"map.marksmove");  // the marks' mover (a build with one mover: none)
        bool unmoved = !frame || (NSEqualRects(frame.bounds, NSMakeRect(0, 0, frame.frame.size.width, frame.frame.size.height)) && !frame.hidden &&
                                  (!move || CGAffineTransformIsIdentity(move.layer.affineTransform)) &&
                                  (!marks || CGAffineTransformIsIdentity(marks.layer.affineTransform)));
        bool drawnNow = !interactivemap::layersMarked();
        // What the window server shows of the map, against the same with every layer drawn again: the layers it holds none of them
        // stale (the end drew what it changed and kept the rest).
        // Each layer drawn again alone, in order (a build without layers: the whole view), the screen read after each: the layers whose
        // drawing again changed it held a stale picture.
        NSData *held = interactivemap::mapShown(), *now = held;
        size_t heldOff = held.length ? 0 : SIZE_MAX;
        std::string staleLayers;
        auto again = [&](NSView *v, const char *name) {
            if (!v || v.hidden || heldOff == SIZE_MAX) return;
            if ([v isKindOfClass:NSClassFromString(@"ADIFMapGroundView")]) [v.layer setNeedsDisplay], [v.layer displayIfNeeded];
            else [v display];
            [NSClassFromString(@"CATransaction") flush];
            NSData *after = interactivemap::mapShown();
            if (size_t d = interactivemap::bytesDiffering(now, after)) {
                heldOff += d, staleLayers += std::string(staleLayers.empty() ? "" : " ") + name;
                // What the screen held and what it showed with that layer drawn again, beside the end's picture, to look at.
                std::ofstream(std::string(dir) + "/" + file + ".held.rgba", std::ios::binary).write((const char *)now.bytes, (std::streamsize)now.length);
                std::ofstream(std::string(dir) + "/" + file + ".held-" + name + ".rgba", std::ios::binary)
                    .write((const char *)after.bytes, (std::streamsize)after.length);
            }
            now = after;
        };
        if (viewWithIdentifier(mapView, @"map.layer.map"))
            for (const char *l : {"ground", "map", "sky", "lines", "spotlines", "markers", "live", "selection", "inhand", "hover", "chrome"})
                again(viewWithIdentifier(mapView, [@"map.layer." stringByAppendingString:@(l)]), l);
        else
            again(mapView, "map");
        SEL drop = NSSelectorFromString(@"dropCachesForTests");
        if ([mapView respondsToSelector:drop]) ((void (*)(id, SEL))objc_msgSend)(mapView, drop);
        NSBitmapImageRep *freshRep = drawnImage(mapView, mapw.backingScaleFactor);
        NSData *fresh = [NSData dataWithBytes:freshRep.bitmapData length:(NSUInteger)(freshRep.bytesPerRow * freshRep.pixelsHigh)];
        bool sharp = unmoved && drawnNow && shownAtView;
        r.endPictures = std::string("drawn ") + ([kept isEqualToData:fresh] ? "same" : "DIFFERENT") + ", shown " +
                        (sharp ? "unmoved and drawn" : "MOVED OR NOT DRAWN") + ", held " +
                        (heldOff == 0 ? "whole"
                         : heldOff == SIZE_MAX ? "UNREAD"
                                               : "STALE (" + std::to_string(heldOff) + " bytes: " + staleLayers + ")");
    }
    if (getenv("ADIFLINT_BENCH_CACHES") && [mapView respondsToSelector:NSSelectorFromString(@"cacheSizesForTests")])
        r.caches = ((NSString *)[mapView valueForKey:@"cacheSizesForTests"]).UTF8String;
    if (s.gesture.rfind("hover", 0) == 0)
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:mid modifierFlags:0 timestamp:0
                                               windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
    return r;
}

std::vector<Scenario> scenarios(const std::set<std::string> &sets, size_t qsos) {
    std::vector<Scenario> out;
    const std::vector<std::string> projections = {"equirect", "mercator", "equalearth", "globe"};
    if (sets.count("matrix"))
        for (const std::string &l : {"default", "heavy"})
            for (const std::string &p : projections)
                for (double z : {1.0, 4.0, 12.0, 30.0}) out.push_back({"matrix", l, p, "drag", z, false});
    if (sets.count("terrain"))  // the terrain at rest, for its pictures: alone on the default layers and with the heavy ones, every
                                // projection at 1x and 4x, by day and by Night
        for (const std::string &l : {"terrain", "heavy"})
            for (bool night : {false, true})
                for (const std::string &p : projections)
                    for (double z : {1.0, 4.0}) out.push_back({"terrain", l, p, "drag", z, night});
    if (sets.count("layers"))
        for (const auto &[name, idents] : heavyLayers()) {
            out.push_back({"layers", name, "equirect", "drag", 4, false});
            out.push_back({"layers", name, "globe", "drag", 1, false});
        }
    if (sets.count("night"))  // heavy at 1x, on the globe and its held keys only on the smallest log: a second and more a frame
        for (const std::string &l : {"default", "heavy"}) {
            if (l == "default" || qsos <= 10000) out.push_back({"night", l, "equirect", "drag", 1, true});
            out.push_back({"night", l, "equirect", "drag", 4, true});
            if (l == "default" || qsos <= 10000) out.push_back({"night", l, "globe", "drag", 1, true});
            if (l == "default" || qsos <= 10000) out.push_back({"night", l, "equirect", "keys", 4, true});
        }
    if (sets.count("hover"))  // pictures, chiefly: the pointer on a contact, a worked county and a park, then hover's steps
        for (const auto &[layers, target] :
             std::vector<std::pair<std::string, std::string>>{{"contacts", "contact"}, {"counties-plain", "area"}, {"default", "park"}}) {
            out.push_back({"hover", layers, "equirect", "hover-" + target, 4, false});
            out.push_back({"hover", layers, "globe", "hover-" + target, 1, false});
        }
    if (sets.count("gestures"))
        for (const std::string &l : {"default", "heavy"}) {
            for (const std::string &g : {"drag", "pan", "pinch", "wheel", "keys"}) out.push_back({"gestures", l, "equirect", g, 4, false});
            for (const std::string &g : {"drag", "pan", "pinch", "keys"}) out.push_back({"gestures", l, "globe", g, 1, false});
            if (l == "heavy") {
                out.push_back({"gestures", l, "equirect", "hover", 4, false});
                out.push_back({"gestures", l, "globe", "hover", 1, false});
            }
        }
    if (sets.count("frames"))  // the frames that aren't a gesture's: a single step (as a gesture's end draws), hover, the spots' tick, a
                               // setting; and by Night a single step, the tick and hover (the heavy set's step and tick on the smallest
                               // log only: seconds a frame)
        for (const std::string &l : {"default", "spots", "heavy"})
            for (const std::string &p : {"equirect", "globe"}) {
                double z = p == "globe" ? 1 : 4;
                if (l != "spots") out.push_back({"frames", l, p, "press", z, false});
                if (l != "default") out.push_back({"frames", l, p, "tick", z, false});
                if (l == "heavy") out.push_back({"frames", l, p, "hover", z, false});
                if (l != "spots") out.push_back({"frames", l, p, "setting", z, false});
                if (l == "default" || (l == "heavy" && qsos <= 10000)) out.push_back({"frames", l, p, "press", z, true});
                // by Night too: the spots' tick and hover (the heavy set's tick on the smallest log only)
                if (l == "spots" || (l == "heavy" && qsos <= 10000)) out.push_back({"frames", l, p, "tick", z, true});
                if (l == "heavy") out.push_back({"frames", l, p, "hover", z, true});
            }
    if (sets.count("typing"))  // a key typed in New QSO, the Map beside it
        for (const char *l : {"default", "heavy"})
            for (const char *p : {"equirect", "globe"}) out.push_back({"typing", l, p, "type", p == std::string("globe") ? 1.0 : 4.0, false});
    if (sets.count("pinch"))  // a large pinch in (from 1x) and out (from 8x; the globe to its floor), flat and the globe, by day and Night
        for (const std::string &l : {"default", "heavy"})
            for (bool night : {false, true}) {
                if (night && l == "heavy" && qsos > 10000) continue;  // a drawn step can take seconds: the smallest log only
                for (const std::string &p : {"equirect", "globe"}) {
                    out.push_back({"pinch", l, p, "pinchin", 1, night});
                    out.push_back({"pinch", l, p, "pinchout", 8, night});
                }
            }
    // "zooms", a drag and a pinch at each zoom (the globe's, the flat map's); "sharp", the globe dragged at each zoom, its turned frame
    // and its end's taken with the marks, hover and the chrome hidden; "texture", the turn's pictures made.
    auto zoomsFrom = [](const char *var, const char *fallback) {
        std::vector<double> out;
        std::stringstream ss(getenv(var) ?: fallback);
        for (std::string x; std::getline(ss, x, ',');)
            if (!x.empty()) out.push_back(std::atof(x.c_str()));
        return out;
    };
    if (sets.count("zooms"))
        for (const std::string &l : {"default", "heavy"}) {
            for (double z : zoomsFrom("ADIFLINT_BENCH_ZOOMS_GLOBE", "0.25,0.5,1,1.5,2,3,4,8,16"))
                for (const std::string &g : {"drag", "pinch"}) out.push_back({"zooms", l, "globe", g, z, false});
            for (double z : zoomsFrom("ADIFLINT_BENCH_ZOOMS_FLAT", "1,2,4,8"))
                for (const std::string &g : {"drag", "pinch"}) out.push_back({"zooms", l, "equirect", g, z, false});
        }
    if (sets.count("sharp"))  // by day and by Night: the turn and the frame each recolour, or one of them
        for (const std::string &l : {"default", "heavy"})
            for (bool night : {false, true})
                for (double z : zoomsFrom("ADIFLINT_BENCH_ZOOMS_SHARP", "0.25,0.5,0.75,1,1.25,1.5,2"))
                    out.push_back({"sharp", l, "globe", "drag", z, night});
    if (sets.count("texture"))
        for (const std::string &l : {"default", "heavy"}) out.push_back({"texture", l, "globe", "texture", 1, false});
    // "reach", how far the globe's turn goes before a step is drawn: held arrow keys (30 repeats at the key repeat's interval) and a drag
    // half way round, at 0.25, 0.5 and 1x, by day and by Night (heavy by Night on the smallest log only: seconds a drawn step).
    if (sets.count("reach"))
        for (const std::string &l : {"default", "heavy"})
            for (bool night : {false, true}) {
                if (night && l == "heavy" && qsos > 10000) continue;
                for (double z : {0.25, 0.5, 1.0})
                    for (const std::string &g : {"keys", "halfdrag"}) out.push_back({"reach", l, "globe", g, z, night});
            }
    // "making", the globe chosen from a flat map and its turn's pictures made: the time, and the main thread's longest hold.
    if (sets.count("making"))
        for (const std::string &l : {"default", "heavy"})
            for (double z : {0.25, 1.0}) out.push_back({"making", l, "globe", "making", z, false});
    if (sets.count("globe"))  // the globe turned and zoomed: at 0.25 (its floor), 1x and 4x, a drag, a pan, held keys, a pinch, a key once
        for (const std::string &l : {"default", "heavy"})
            for (double z : {0.25, 1.0, 4.0})
                for (const std::string &g : {"drag", "pan", "keys", "pinch", "press"}) out.push_back({"globe", l, "globe", g, z, false});
    if (sets.count("ends"))  // each gesture's end, for its pictures: every projection at 1x, 4x and 30x, by day and by Night
        for (const std::string &l : {"default", "heavy"})
            for (bool night : {false, true}) {
                if (night && l == "heavy" && qsos > 10000) continue;  // seconds a frame: the smallest log only
                for (const std::string &p : projections)
                    for (double z : {1.0, 4.0, 30.0})
                        for (const std::string &g : {"drag", "pan", "pinch", "wheel", "keys"}) out.push_back({"ends", l, p, g, z, night});
            }
    return out;
}

#pragma mark - Results

struct Stats {
    double median = NAN, p95 = NAN, worst = NAN, mean = NAN;
};
Stats stats(const std::vector<double> &v) {
    Stats s;
    if (v.empty()) return s;
    s.median = quantile(v, 0.5), s.p95 = quantile(v, 0.95), s.worst = *std::max_element(v.begin(), v.end());
    double sum = 0;
    for (double x : v) sum += x;
    s.mean = sum / (double)v.size();
    return s;
}

std::string num(double v, int places = 2) {
    if (std::isnan(v)) return "";
    char s[32];
    std::snprintf(s, sizeof s, "%.*f", places, v);
    return s;
}

void writeResults(const std::string &out, const std::vector<std::string> &setup, const std::vector<Result> &results,
                  const std::vector<std::string> &maps) {
    std::ofstream tsv(out + ".tsv"), md(out + ".md");
    tsv << "scenario\tlog\tset\tlayers\tprojection\tzoom\tpalette\tgesture\tload\tmeasure\tn\tmedian_ms\tp95_ms\tworst_ms\tmean_ms\n";
    md << "# Map benchmark\n\n";
    for (const std::string &l : setup) md << "- " << l << "\n";
    md << "\nFrame: the step's event handled, the map displayed (drawRect) and committed, in ms; budget 16.7 ms at 60 Hz, 8.3 ms at "
          "120 Hz. Top layers: the intervals' medians inside the frame.\n\n";
    md << "| Scenario | Frames drawn | Turned | Median | p95 | Worst | drawRect median | Handler median | Refill | Top intervals (median ms) | End "
          "(drawn) | End latency | Refill at (during) | Longest hold |\n";
    md << "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n";
    for (const Result &r : results) {
        const Scenario &s = r.scenario;
        std::string prefix = r.name + "\t" + r.name.substr(0, r.name.find('/')) + "\t" + s.set + "\t" + s.layers + "\t" + s.projection + "\t" +
                             num(s.zoom, 0) + "\t" + (s.night ? "night" : "day") + "\t" + s.gesture + "\t" + r.load + "\t";
        auto row = [&](const std::string &measure, const std::vector<double> &v) {
            Stats st = stats(v);
            tsv << prefix << measure << "\t" << v.size() << "\t" << num(st.median, 3) << "\t" << num(st.p95, 3) << "\t" << num(st.worst, 3)
                << "\t" << num(st.mean, 3) << "\n";
            return st;
        };
        std::vector<double> total, handler, display, commit;
        std::map<std::string, std::vector<double>> named;
        for (const Step &st : r.steps) {
            total.push_back(st.total()), handler.push_back(st.handler), display.push_back(st.display), commit.push_back(st.commit);
            for (const auto &[n, v] : st.intervals) named[n];
        }
        for (const Step &st : r.steps)
            for (auto &[n, v] : named) {
                auto it = st.intervals.find(n);
                v.push_back(it == st.intervals.end() ? 0 : it->second);
            }
        Stats t = row("frame", total);
        row("handler", handler), row("display", display), row("commit", commit);
        Stats draw = named.count("drawRect") ? stats(named["drawRect"]) : Stats();
        Stats hand = stats(handler);
        std::vector<std::pair<double, std::string>> top;
        for (const auto &[n, v] : named) {
            Stats st = row(n, v);
            if (n != "drawRect" && n != "drawMap" && n.rfind("handler:", 0) != 0) top.emplace_back(st.median, n);
        }
        tsv << prefix << "refill\t1\t" << num(r.refill, 3) << "\t\t\t\n";
        if (r.ended) {  // the gesture's end: its frame (event, drawRect, commit), and from the last step to that frame committed
            tsv << prefix << "end\t1\t" << num(r.end.total(), 3) << "\t\t\t\n";
            tsv << prefix << "endHandler\t1\t" << num(r.end.handler, 3) << "\t\t\t\n";
            tsv << prefix << "endDisplay\t1\t" << num(r.end.display, 3) << "\t\t\t\n";
            tsv << prefix << "endCommit\t1\t" << num(r.end.commit, 3) << "\t\t\t\n";
            tsv << prefix << "endLatency\t1\t" << num(r.endLatency, 3) << "\t\t\t\n";
            for (const auto &[n, v] : r.end.intervals) tsv << prefix << "end:" << n << "\t1\t" << num(v, 3) << "\t\t\t\n";  // where it goes
        }
        tsv << prefix << "refillAt\t1\t" << num(r.refillAt, 3) << "\t\t\t\n";
        tsv << prefix << "footprintMB\t1\t" << num(r.footprint, 1) << "\t\t\t\n";
        tsv << prefix << "refillsDuring\t1\t" << r.refillsDuring << "\t\t\t\n";
        tsv << prefix << "drawn\t1\t" << r.drew << "\t\t\t\n";
        tsv << prefix << "turned\t1\t" << r.turned << "\t\t\t\n";
        tsv << prefix << "turnedUntil\t1\t" << num(r.turnedUntil, 1) << "\t\t\t\n";
        tsv << prefix << "degrees\t1\t" << num(r.degrees, 1) << "\t\t\t\n";
        tsv << prefix << "holdLongest\t1\t" << num(r.holdLongest, 3) << "\t\t\t\n";
        tsv << prefix << "holdsOver50\t1\t" << r.holdsOver50 << "\t\t\t\n";
        if (!std::isnan(r.made)) tsv << prefix << "made\t1\t" << num(r.made, 1) << "\t\t\t\n";
        if (!std::isnan(r.apart8)) {  // "sharp": the turned frame against the sharp one, % of the pixels past 8, 32, 64 levels; the mean
            tsv << prefix << "apart8pct\t1\t" << num(r.apart8, 3) << "\t\t\t\n";
            tsv << prefix << "apart32pct\t1\t" << num(r.apart32, 3) << "\t\t\t\n";
            tsv << prefix << "apart64pct\t1\t" << num(r.apart64, 3) << "\t\t\t\n";
            tsv << prefix << "apartMean\t1\t" << num(r.apartMean, 3) << "\t\t\t\n";
            tsv << prefix << "lastTurned\t1\t" << (r.lastTurned ? 1 : 0) << "\t\t\t\n";
        }
        for (const auto &[name, mb] : r.memory) tsv << prefix << name << "\t1\t" << num(mb, 1) << "\t\t\t\n";
        std::sort(top.rbegin(), top.rend());
        std::string tops;
        for (size_t i = 0; i < top.size() && i < 4; ++i) tops += (i ? ", " : "") + top[i].second + " " + num(top[i].first, 1);
        md << "| " << r.name << " | " << r.drew << "/" << r.steps.size() << " | " << r.turned
           << (std::isnan(r.turnedUntil) ? "" : " (" + num(r.turnedUntil, 0) + " of " + num(r.degrees, 0) + " degrees)") << " | "
           << num(t.median, 1) << " | " << num(t.p95, 1) << " | "
           << num(t.worst, 1) << " | " << num(draw.median, 1) << " | " << num(hand.median, 2) << " | " << num(r.refill, 1) << " | " << tops
           << " | " << (r.ended ? num(r.end.total(), 1) + (r.end.drew ? " (drawn)" : "") : "") << " | " << num(r.endLatency, 1) << " | "
           << num(r.refillAt, 1) << " (" << r.refillsDuring << ") | " << num(r.holdLongest, 1) << " |\n";
    }
    if (std::any_of(results.begin(), results.end(), [](const Result &r) { return !std::isnan(r.apart8); })) {
        md << "\n## The turned frame against the sharp one (the set \"sharp\")\n\n"
              "The globe dragged, the marks, hover and the chrome hidden: its last step's frame as the window server shows it (turned on the "
              "GPU when its pictures cover the view) against the sharp frame drawn at its end, the same view. Each pixel's difference is the "
              "largest of its red, green and blue ones; the share of the picture's pixels past 8, 32 and 64 levels, and the mean.\n\n"
              "| Scenario | Last step turned | Past 8 (%) | Past 32 (%) | Past 64 (%) | Mean |\n|---|---|---|---|---|---|\n";
        for (const Result &r : results)
            if (!std::isnan(r.apart8))
                md << "| " << r.name << " | " << (r.lastTurned ? "yes" : "no (drawn)") << " | " << num(r.apart8, 2) << " | " << num(r.apart32, 2)
                   << " | " << num(r.apart64, 2) << " | " << num(r.apartMean, 2) << " |\n";
        if (!maps.empty()) {
            md << "\nWhere the worst of each log, layer set and palette (by the share past 32 levels) differs, the sharp frame dimmed to a quarter, "
                  "past 32 levels red, past 8 yellow:\n\n";
            for (const std::string &m : maps) md << "- " << m << "\n";
        }
    }
    bool notes = std::any_of(results.begin(), results.end(),
                             [](const Result &r) { return !r.hovered.empty() || !r.caches.empty() || !r.endPictures.empty(); });
    if (notes) md << "\n## The pointer's targets, the Map's caches and the end's pictures\n\n";
    for (const Result &r : results) {
        if (!r.hovered.empty()) md << "- " << r.name << ": on " << r.hovered << "\n";
        if (!r.caches.empty()) md << "- " << r.name << ": kept " << r.caches << "\n";
        if (!r.endPictures.empty()) md << "- " << r.name << ": the end's pictures against those drawn with nothing kept: " << r.endPictures << "\n";
    }
}

std::set<std::string> listFromEnv(const char *var, const char *fallback) {
    std::set<std::string> out;
    std::stringstream ss(getenv(var) ?: fallback);
    for (std::string x; std::getline(ss, x, ',');)
        if (!x.empty()) out.insert(x);
    return out;
}

}  // namespace

#pragma mark - The benchmark

void benchmark() {
    const char *outEnv = getenv("ADIFLINT_BENCH_OUT");
    std::string out = outEnv ? outEnv : std::string(tmp.UTF8String) + "/map-benchmark";
    std::string logsDir = out + "-logs";
    [[NSFileManager defaultManager] createDirectoryAtPath:@(logsDir.c_str()) withIntermediateDirectories:YES attributes:nil error:nil];
    std::set<std::string> sets = listFromEnv("ADIFLINT_BENCH_SETS", "matrix,layers,night,gestures");
    std::vector<size_t> sizes;
    for (const std::string &s : listFromEnv("ADIFLINT_BENCH_LOGS", "10000,30000,100000")) sizes.push_back((size_t)std::atol(s.c_str()));
    std::sort(sizes.begin(), sizes.end());
    std::set<std::string> only = listFromEnv("ADIFLINT_BENCH_ONLY", "");
    int steps = getenv("ADIFLINT_BENCH_STEPS") ? std::max(2, std::atoi(getenv("ADIFLINT_BENCH_STEPS"))) : 60;
    std::vector<std::string> setup;
    std::vector<Result> results;
    struct Worst {  // the set "sharp": the scenario of a log, layer set and palette whose turned frame is furthest from its sharp one
        double apart32 = NAN;
        std::string name;
        NSData *turned = nil, *sharp = nil;
        size_t width = 0;
    };
    std::map<std::string, Worst> worst;
    {  // the spots the Spots layer asks for, from the fixtures' folder (a copy: tools/map-benchmark.sh)
        std::string spots = spotsJson((long long)time(nullptr), kSpots);
        std::ofstream(std::string(argv[2]) + "/spothole/map-spots.json", std::ios::binary) << spots;
        setup.push_back("Spots: " + std::to_string(kSpots) + " (generated, Spothole's form, in the last 20 minutes)");
    }
    ((void (*)(id, SEL, HookFn))objc_msgSend)(NSClassFromString(@"ADIFMapView"), NSSelectorFromString(@"setTimingHook:"), timingHook);
    for (size_t qsos : sizes) {
        std::string text = makeLog(qsos);
        std::string path = logsDir + "/map-bench-" + std::to_string(qsos) + ".adi";
        std::ofstream(path, std::ios::binary) << text;
        setup.push_back("Log " + std::to_string(qsos) + " QSOs: " + std::to_string(text.size()) + " bytes, SHA-256 " + sha256(text));
        H.doc = text;
        H.path = path;
        NSString *before = interactivemap::mapw ? interactivemap::mapSummary() : nil;
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        uint64_t opened = 0;  // the Map's first open: when its command was chosen
        double openMade = NAN;
        if (!interactivemap::mapw) {
            opened = mach_absolute_time();
            run("Map & Explorer...");  // its window made and shown at once (map::cmdMap)
            openMade = ms(mach_absolute_time() - opened);
            interactivemap::mapw = windowIdentified(@"map.window");
            NSMutableArray *views = [NSMutableArray array];
            collect(interactivemap::mapw.contentView, NSClassFromString(@"ADIFMapView"), views);
            interactivemap::mapView = views.firstObject;
            interactivemap::proj = findPopupWith(interactivemap::mapw.contentView, @"Mercator");
        }
        waitUntil([&] { return interactivemap::mapw && ![interactivemap::mapSummary() isEqualToString:before ?: @""]; }, 60);
        if (opened) {
            double openShown = ms(mach_absolute_time() - opened);
            setup.push_back("The Map's first open: its window made and shown in " + num(openMade, 1) + " ms; the log on it after " +
                            num(openShown, 1) + " ms");
            std::printf("map-benchmark: first open %.1f ms (made and shown), the log on it after %.1f ms\n", openMade, openShown);
            std::fflush(stdout);
        }
        if (!mapView) {
            std::printf("map-benchmark: no map\n");
            return;
        }
        // The map at 1440 x 900 points, the window round it as large as that needs.
        unconstrainWindows();
        for (int k = 0; k < 3; ++k) {
            [mapw.contentView layoutSubtreeIfNeeded];
            NSSize now = mapView.bounds.size, content = mapw.contentView.frame.size;
            if (now.width == 1440 && now.height == 900) break;
            [mapw setContentSize:NSMakeSize(content.width + 1440 - now.width, content.height + 900 - now.height)];
        }
        [mapw.contentView layoutSubtreeIfNeeded];
        if (results.empty()) {
            NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
            NSScreen *screen = mapw.screen ?: NSScreen.mainScreen;
            long hz = 60;
            if (@available(macOS 12.0, *)) hz = (long)screen.maximumFramesPerSecond;
            setup.push_back("Map view " + num(mapView.bounds.size.width, 0) + " x " + num(mapView.bounds.size.height, 0) +
                            " points (clear of the floating controls: " +
                            num(clear.size.width, 0) + " x " + num(clear.size.height, 0) + "); window content " +
                            num(mapw.contentView.frame.size.width, 0) + " x " + num(mapw.contentView.frame.size.height, 0) + "; backing scale " +
                            num(mapw.backingScaleFactor, 1) + "; screen " + num(screen.frame.size.width, 0) + " x " +
                            num(screen.frame.size.height, 0) +
                            " points, up to " + std::to_string(hz) + " Hz");
            std::string dir = std::string(argv[1]).substr(0, std::string(argv[1]).find_last_of('/'));
            for (const char *f : {"map-detail.bin", "relief.jpg"}) {
                struct stat st{};
                bool there = stat((dir + "/" + f).c_str(), &st) == 0;
                setup.push_back(std::string(f) + (there ? " present (" + std::to_string((long long)st.st_size) + " bytes)" : " missing"));
            }
            setup.push_back("POTA park list (generated): " + std::to_string(kParks) + " parks; the harness's own fixture has 7");
            setup.push_back("Load average at the start: " + loadAverage());
            setup.push_back("The key repeat's interval (NSEvent keyRepeatInterval): " + num(NSEvent.keyRepeatInterval * 1000, 1) + " ms");
        }
        if (getenv("ADIFLINT_BENCH_CONTACT") || sets.count("typing")) {
            contactInHand();
            setup.push_back(std::string("New QSO open, with ") + qsoControl(qsoWindow(), @"CALL").stringValue.UTF8String + " at " +
                            qsoControl(qsoWindow(), @"GRIDSQUARE").stringValue.UTF8String + " in it");
        }
        setup.push_back(std::to_string(qsos) + " QSOs on the map: " + std::string(interactivemap::mapSummary().UTF8String ?: ""));
        for (const Scenario &s : scenarios(sets, qsos)) {
            std::string name = s.name(qsos);
            if (!only.empty() && std::none_of(only.begin(), only.end(), [&](const std::string &o) { return name.find(o) != std::string::npos; }))
                continue;
            Result r;
            @autoreleasepool {  // what the steps' drawing left to the pool (made outside the run loop's own pools) let go each scenario
                r = runScenario(s, qsos, steps);
            }
            {  // the process's memory then: the Map's layers' backing stores among it
                task_vm_info_data_t vm{};
                mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
                if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &n) == KERN_SUCCESS)
                    r.footprint = (double)vm.phys_footprint / 1048576.0;
            }
            if (getenv("ADIFLINT_BENCH_FOOTPRINT")) {  // and by store: the footprint tool's categories, the Map's own stores
                for (const auto &[name, mb] : footprintByCategory()) r.memory["fp:" + name] = mb;
                for (NSString *hook : @[ @"pictureStoresForTests", @"turnStoresForTests", @"reliefStoresForTests" ])
                    for (const auto &[name, mb] : storesOf(hook)) r.memory["store:" + name] = mb;
            }
            Stats t = stats([&] {
                std::vector<double> v;
                for (const Step &st : r.steps) v.push_back(st.total());
                return v;
            }());
            std::printf("%-58s drew %zu/%zu turned %zu  median %8.2f  p95 %8.2f  worst %8.2f ms  refill %6.1f  end %8.2f%s  latency %8.2f  refill at "
                        "%7.1f (%zu)  hold %7.1f  load %s%s%s%s%s\n",
                        name.c_str(), r.drew, r.steps.size(), r.turned, t.median, t.p95, t.worst, r.refill, r.ended ? r.end.total() : NAN,
                        r.end.drew ? "*" : " ", r.endLatency, r.refillAt, r.refillsDuring, r.holdLongest, r.load.c_str(),
                        r.endPictures.empty() ? "" : "  pictures: ", r.endPictures.c_str(), s.set == "making" ? "  " : "",
                        s.set == "making" ? r.caches.c_str() : "");
            std::fflush(stdout);
            if (!std::isnan(r.apart8)) {  // "sharp": the worst of its log, layers and palette kept for its map, the others' pictures let go
                std::printf("%-58s turned against sharp: last step turned %d; past 8 %.2f%%, past 32 %.2f%%, past 64 %.2f%%, mean %.2f\n",
                            name.c_str(), r.lastTurned, r.apart8, r.apart32, r.apart64, r.apartMean);
                std::fflush(stdout);
                std::string kind = std::to_string(qsos / 1000) + "k-" + s.layers + "-" + (s.night ? "night" : "day");
                Worst &w = worst[kind];
                if (!(w.apart32 >= r.apart32)) w = {r.apart32, name, r.turnedPicture, r.sharpPicture, r.pictureWidth};
                r.turnedPicture = r.sharpPicture = nil;
            }
            results.push_back(std::move(r));
        }
    }
    std::vector<std::string> maps;
    for (const auto &[kind, w] : worst) {
        std::string path = out + "-sharp-" + kind + ".png";
        writeApartMap(w.turned, w.sharp, w.width, path);
        maps.push_back(kind + ": " + w.name + " (past 32 levels " + num(w.apart32, 2) + "%), " + path.substr(path.find_last_of('/') + 1));
    }
    ((void (*)(id, SEL, HookFn))objc_msgSend)(NSClassFromString(@"ADIFMapView"), NSSelectorFromString(@"setTimingHook:"), nullptr);
    setup.push_back("Load average at the end: " + loadAverage());
    writeResults(out, setup, results, maps);
    std::printf("map-benchmark: %zu scenarios, results in %s.md and %s.tsv\n", results.size(), out.c_str(), out.c_str());
    [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
}

}  // namespace mapbenchmark
