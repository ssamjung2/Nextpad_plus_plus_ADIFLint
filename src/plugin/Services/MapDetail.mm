#import "Services/MapDetail.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Timers.h"

#include "adif_worked.h"
#include "adif_world.h"

#include <sys/stat.h>

#include <algorithm>
#include <cmath>
#include <map>
#include <regex>

NSString *const ADIFMapDetailChangedNotification = @"ADIFMapDetailChanged";

namespace mapdetail {
namespace {

namespace pm = adif::pmtiles;

// The 50 states and DC, by the postal codes the Map's state outlines carry.
const std::map<std::string, const char *> &stateNames() {
    static const std::map<std::string, const char *> names = {
        {"AL", "Alabama"},       {"AK", "Alaska"},         {"AZ", "Arizona"},        {"AR", "Arkansas"},       {"CA", "California"},
        {"CO", "Colorado"},      {"CT", "Connecticut"},    {"DE", "Delaware"},       {"DC", "District of Columbia"},
        {"FL", "Florida"},       {"GA", "Georgia"},        {"HI", "Hawaii"},         {"ID", "Idaho"},          {"IL", "Illinois"},
        {"IN", "Indiana"},       {"IA", "Iowa"},           {"KS", "Kansas"},         {"KY", "Kentucky"},       {"LA", "Louisiana"},
        {"ME", "Maine"},         {"MD", "Maryland"},       {"MA", "Massachusetts"},  {"MI", "Michigan"},       {"MN", "Minnesota"},
        {"MS", "Mississippi"},   {"MO", "Missouri"},       {"MT", "Montana"},        {"NE", "Nebraska"},       {"NV", "Nevada"},
        {"NH", "New Hampshire"}, {"NJ", "New Jersey"},     {"NM", "New Mexico"},     {"NY", "New York"},       {"NC", "North Carolina"},
        {"ND", "North Dakota"},  {"OH", "Ohio"},           {"OK", "Oklahoma"},       {"OR", "Oregon"},         {"PA", "Pennsylvania"},
        {"RI", "Rhode Island"},  {"SC", "South Carolina"}, {"SD", "South Dakota"},   {"TN", "Tennessee"},      {"TX", "Texas"},
        {"UT", "Utah"},          {"VT", "Vermont"},        {"VA", "Virginia"},       {"WA", "Washington"},     {"WV", "West Virginia"},
        {"WI", "Wisconsin"},     {"WY", "Wyoming"}};
    return names;
}

const char kBuilds[] = "https://build-metadata.protomaps.dev/builds.json";
const char kBuildBase[] = "https://build.protomaps.com/";

std::string mapsDir() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/maps";
}

std::string bytesText(uint64_t n) {
    char buf[32];
    if (n >= 1000000000ull) snprintf(buf, sizeof buf, "%.1f GB", n / 1e9);
    else if (n >= 1000000ull) snprintf(buf, sizeof buf, "%.0f MB", n / 1e6);
    else snprintf(buf, sizeof buf, "%.0f KB", std::max(1.0, n / 1e3));
    return buf;
}

std::string grouped(uint64_t n) {
    std::string s = std::to_string(n);
    for (int i = (int)s.size() - 3; i > 0; i -= 3) s.insert((size_t)i, ",");
    return s;
}

std::string buildDate(const std::string &build) {  // 20261018 -> 2026-10-18
    return build.size() == 8 ? build.substr(0, 4) + "-" + build.substr(4, 2) + "-" + build.substr(6, 2) : build;
}

// A file name's region name: no slashes, colons or leading dots.
std::string fileSafe(std::string s) {
    for (char &c : s)
        if (c == '/' || c == ':' || c == '\\' || (unsigned char)c < 32) c = '-';
    while (!s.empty() && s[0] == '.') s.erase(0, 1);
    return s.empty() ? "Region" : s;
}

bool (^gShownArea)(std::array<double, 4> *box) = nil;  // setShownAreaHandler's

struct Area {
    std::string name;
    std::vector<std::vector<std::pair<double, double>>> rings;
    std::array<double, 4> bounds{180, 90, -180, -90};
};

bool area(const std::string &choice, Area *out) {
    auto boundsOf = [](Area &a) {
        for (const auto &r : a.rings)
            for (const auto &[lon, lat] : r)
                a.bounds = {std::min(a.bounds[0], lon), std::min(a.bounds[1], lat), std::max(a.bounds[2], lon), std::max(a.bounds[3], lat)};
    };
    if (choice == "view") {
        std::array<double, 4> b{};
        if (!gShownArea || !gShownArea(&b)) return false;
        char name[64];
        snprintf(name, sizeof name, "Map area %.2f%c %.2f%c", std::fabs((b[1] + b[3]) / 2), (b[1] + b[3]) >= 0 ? 'N' : 'S',
                 std::fabs((b[0] + b[2]) / 2), (b[0] + b[2]) >= 0 ? 'E' : 'W');
        out->name = name;
        out->rings = {{{b[0], b[1]}, {b[2], b[1]}, {b[2], b[3]}, {b[0], b[3]}}};
        boundsOf(*out);
        return true;
    }
    adif::Overlay o;
    std::string key;
    if (choice.rfind("state:", 0) == 0) o = adif::Overlay::UsStates, key = choice.substr(6);
    else if (choice.rfind("country:", 0) == 0) o = adif::Overlay::Countries, key = choice.substr(8);
    else return false;
    const adif::AreaIndex &index = adif::areaIndex(o);
    size_t i = index.byName(key);
    if (i == adif::AreaIndex::npos) return false;
    out->rings = index.area(i).rings;
    auto named = stateNames().find(key);
    out->name = o == adif::Overlay::UsStates && named != stateNames().end() ? named->second : key;
    boundsOf(*out);
    return !out->rings.empty();
}

// ── The downloaded regions ───────────────────────────────────────────────────

std::vector<Region> gRegions;
bool gLoaded = false;
long gDirTime = -1;  // the folder's last change, as last read: files added by hand show too

long dirTime() {
    struct stat st{};
    return mapsDir().empty() || stat(mapsDir().c_str(), &st) != 0 ? 0 : (long)st.st_mtimespec.tv_sec * 1000 + st.st_mtimespec.tv_nsec / 1000000;
}

void load() {
    gLoaded = true;
    gDirTime = dirTime();
    gRegions.clear();
    std::string dir = mapsDir();
    if (dir.empty()) return;
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@(dir.c_str()) error:nil];
    static const std::regex kName("^(.+) z([0-9]{1,2}) ([0-9]{8})\\.pmtiles$");
    for (NSString *f in [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        std::string file = f.UTF8String ?: "";
        std::smatch m;
        if (!std::regex_match(file, m, kName)) continue;
        Region r;
        r.path = dir + "/" + file, r.name = m[1], r.maxZoom = std::atoi(m[2].str().c_str()), r.build = m[3];
        auto a = std::make_shared<pm::Archive>();
        std::string why;
        if (!a->open(r.path, &why) || a->header().tileType != pm::kMvt) continue;
        struct stat st{};
        if (stat(r.path.c_str(), &st) == 0) r.bytes = (uint64_t)st.st_size;
        const pm::Header &h = a->header();
        r.bounds = {h.minLonE7 / 1e7, h.minLatE7 / 1e7, h.maxLonE7 / 1e7, h.maxLatE7 / 1e7};
        r.archive = std::move(a);
        gRegions.push_back(std::move(r));
    }
}

void changed() {
    load();
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFMapDetailChangedNotification object:nil];
}

// ── Checking and downloading ─────────────────────────────────────────────────

struct Job {
    unsigned generation = 0;
    std::string choice;
    int zoom = 0;
    Area where;
    bool checking = false, checked = false, downloading = false;
    NSURL *url = nil;
    NSString *etag = nil;
    std::string build;
    std::unique_ptr<pm::Extract> extract;
    std::vector<pm::Range> ranges;
    size_t next = 0, written = 0;
    int inFlight = 0;
    std::map<size_t, std::string> ready;  // fetched, waiting for the ranges before them
    std::map<size_t, int> tries;
    uint64_t done = 0, total = 0;
    NSFileHandle *out = nil;
    NSString *partial = nil;
    NSMutableArray<NSURLSessionTask *> *tasks = [NSMutableArray array];
    void (^progress)(NSString *) = nil;
    void (^finished)(BOOL, NSString *) = nil;
    void (^checkDone)(BOOL, NSString *) = nil;  // a check's caller, until it is told
};
Job job;

// The longest a whole check may take: past it, what is still on its way is cancelled and the check ends saying so (a request that
// neither answers nor fails would otherwise hold Check Size for Network.mm's 15-minute limit).
constexpr NSTimeInterval kCheckLimit = 120;

void track(NSURLSessionTask *t) {
    if (t) [job.tasks addObject:t];
}

void clearDownload() {
    for (NSURLSessionTask *t in job.tasks) [t cancel];
    [job.tasks removeAllObjects];
    if (job.out) [job.out closeFile];
    job.out = nil;
    if (job.partial) [[NSFileManager defaultManager] removeItemAtPath:job.partial error:nil];
    job.partial = nil;
    job.downloading = false;
    job.ready.clear();
    job.tries.clear();
    job.inFlight = 0;
}

// The directories, a request (up to 4 at once) per range; then done.
void readDirectories(unsigned gen, void (^done)(BOOL ok, NSString *message)) {
    if (gen != job.generation) return;
    if (job.extract->planned()) return done(YES, nil);
    std::vector<pm::Range> ranges = job.extract->directoryRanges();
    if (ranges.empty()) return done(NO, T(@"The build's directories didn't lead to the region's tiles."));
    __block size_t left = ranges.size();
    __block BOOL failed = NO;
    for (const pm::Range &r : ranges) {
        pm::Range range = r;
        track(ADIFFetchRange(job.url, r.offset, r.length, job.etag, ^(NSData *bytes, NSString *, NSString *error) {
            if (gen != job.generation || failed) return;
            std::string why;
            if (error || !job.extract->addDirectories(range, std::string_view((const char *)bytes.bytes, bytes.length), &why)) {
                failed = YES;
                return done(NO, error ?: TF(@"Reading the build's directories: {why}", @{@"why" : @(why.c_str())}));
            }
            if (--left == 0) readDirectories(gen, done);
        }));
    }
}

void pump();

void fail(NSString *message) {
    void (^finished)(BOOL, NSString *) = job.finished;
    clearDownload();
    job.checked = false;
    if (finished) finished(NO, message);
}

void finish() {
    [job.out closeFile];
    job.out = nil;
    std::string name = fileSafe(job.where.name);
    std::string dir = mapsDir(), file = name + " z" + std::to_string(job.zoom) + " " + job.build + ".pmtiles";
    NSString *final = @((dir + "/" + file).c_str());
    NSError *err = nil;
    NSURL *finalUrl = [NSURL fileURLWithPath:final], *partialUrl = [NSURL fileURLWithPath:job.partial];
    BOOL moved = [[NSFileManager defaultManager] fileExistsAtPath:final]
                     ? [[NSFileManager defaultManager] replaceItemAtURL:finalUrl withItemAtURL:partialUrl backupItemName:nil options:0 resultingItemURL:nil error:&err]
                     : [[NSFileManager defaultManager] moveItemAtPath:job.partial toPath:final error:&err];
    job.partial = moved ? nil : job.partial;
    if (moved)  // the same region downloaded before (another zoom or build): replaced, now that the new one is kept
        for (const Region &r : regions())
            if (r.name == name && r.path != dir + "/" + file) [[NSFileManager defaultManager] removeItemAtPath:@(r.path.c_str()) error:nil];
    void (^finished)(BOOL, NSString *) = job.finished;
    uint64_t total = job.total;
    clearDownload();
    job.checked = false;
    changed();
    if (finished)
        finished(moved, moved ? @(trf("Downloaded {region}: {size}. Zoom in on the Map to see it.", {{"region", job.where.name}, {"size", bytesText(total)}}).c_str())
                              : TF(@"Couldn't keep the download: {why}", @{@"why" : err.localizedDescription ?: T(@"unknown error")}));
}

void fetchRange(size_t i) {
    unsigned gen = job.generation;
    const pm::Range r = job.ranges[i];
    ++job.inFlight;
    track(ADIFFetchRange(job.url, r.offset, r.length, job.etag, ^(NSData *bytes, NSString *, NSString *error) {
        if (gen != job.generation || !job.downloading) return;
        --job.inFlight;
        if (error) {
            bool changedOnServer = [error containsString:@"412"];  // every "it changed" message says HTTP 412, in any language
            if (!changedOnServer && ![error isEqualToString:T(@"Stopped.")] && job.tries[i]++ < 2) return fetchRange(i);  // once or twice more
            return fail(changedOnServer ? T(@"Protomaps published a new build while this one was downloading. Check Size again for the new one.")
                                        : TF(@"The download stopped: {why}", @{@"why" : error}));
        }
        job.ready[i] = job.extract->copyFrom(i, std::string_view((const char *)bytes.bytes, bytes.length));
        while (job.ready.count(job.written)) {
            std::string &chunk = job.ready[job.written];
            @try {
                [job.out writeData:[NSData dataWithBytes:chunk.data() length:chunk.size()]];
            } @catch (NSException *e) {
                return fail(TF(@"Couldn't write the map file: {why}", @{@"why" : e.reason ?: T(@"disk full?")}));
            }
            job.done += chunk.size();
            job.ready.erase(job.written++);
        }
        if (job.progress)
            job.progress(@(trf("Downloading {region}: {done} of {total}…", {{"region", job.where.name}, {"done", bytesText(job.done)}, {"total", bytesText(job.total)}}).c_str()));
        if (job.written == job.ranges.size()) return finish();
        pump();
    }));
}

void pump() {
    while (job.downloading && job.inFlight < 4 && job.next < job.ranges.size()) fetchRange(job.next++);
}

}  // namespace

void setShownAreaHandler(bool (^handler)(std::array<double, 4> *box)) { gShownArea = handler; }
bool shownArea(std::array<double, 4> *box) { return gShownArea && gShownArea(box); }

// A downloaded region's outline for its Settings card: the state's or country's rings, north up, the longitude narrowed by
// the latitude; nil when it has none (the area shown on the Map).
NSBezierPath *outlinePath(const Region &region) {
    std::string choice;
    for (const auto &[code, name] : stateNames())
        if (region.name == name) choice = "state:" + code;
    if (choice.empty()) choice = "country:" + region.name;
    Area a;
    if (!area(choice, &a)) return nil;
    double lonScale = std::cos((a.bounds[1] + a.bounds[3]) / 2 * M_PI / 180);
    NSBezierPath *path = [NSBezierPath bezierPath];
    for (const auto &ring : a.rings) {
        for (size_t i = 0; i < ring.size(); ++i) {
            NSPoint p = NSMakePoint(ring[i].first * lonScale, ring[i].second);
            if (i == 0) [path moveToPoint:p];
            else [path lineToPoint:p];
        }
        if (!ring.empty()) [path closePath];
    }
    return path;
}

std::vector<Choice> choices(bool mapOpen) {
    std::vector<Choice> out;
    if (mapOpen) out.push_back({"view", tr("The area shown on the Map")});
    std::vector<std::pair<std::string, std::string>> states;
    const adif::AreaIndex &si = adif::areaIndex(adif::Overlay::UsStates);
    for (size_t i = 0; i < si.size(); ++i) {
        auto n = stateNames().find(si.area(i).name);
        if (n != stateNames().end()) states.push_back({n->second, si.area(i).name});
    }
    std::sort(states.begin(), states.end());
    for (const auto &[name, code] : states) out.push_back({"state:" + code, name + std::string(" (US)")});
    std::vector<std::string> countries;
    const adif::AreaIndex &ci = adif::areaIndex(adif::Overlay::Countries);
    for (size_t i = 0; i < ci.size(); ++i) countries.push_back(ci.area(i).name);
    std::sort(countries.begin(), countries.end());
    countries.erase(std::unique(countries.begin(), countries.end()), countries.end());
    for (const std::string &c : countries) out.push_back({"country:" + c, c});
    return out;
}

const std::vector<Level> &levels() {
    static const std::vector<Level> l = {
        {15, N_("Detailed"), N_("Streets and buildings (zoom 15)"), N_("streets and buildings"),
         N_("Streets and roads with their names, each building on its own, parks, land use, water and rail, and the names of towns "
            "and neighbourhoods. The largest download.")},
        {13, N_("Normal"), N_("Roads and towns (zoom 13)"), N_("roads and towns"),
         N_("More roads and the names of more towns. Buildings are drawn as merged blocks, not one by one. A middle-sized download.")},
        {11, N_("Basic"), N_("Main roads (zoom 11)"), N_("main roads"),
         N_("The main roads, the names of towns and cities, and water and large parks. Buildings are merged blocks. The smallest "
            "download.")},
    };
    return l;
}

const Level *levelAt(int zoom) {
    for (const Level &l : levels())
        if (l.zoom == zoom) return &l;
    return nullptr;
}

const std::vector<Region> &regions() {
    if (!gLoaded || dirTime() != gDirTime) {
        bool had = gLoaded;
        load();
        if (had)  // later: this may be asked while the Map draws
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:ADIFMapDetailChangedNotification object:nil];
            });
    }
    return gRegions;
}

bool remove(const std::string &path, std::string *why) {
    if (job.downloading) {
        if (why) *why = tr("Wait for the download to finish, or stop it.");
        return false;
    }
    bool known = false;
    for (const Region &r : regions()) known |= r.path == path;
    NSError *err = nil;
    if (!known || ![[NSFileManager defaultManager] removeItemAtPath:@(path.c_str()) error:&err]) {
        if (why) *why = err ? std::string(err.localizedDescription.UTF8String ?: "") : tr("not a downloaded region");
        return false;
    }
    changed();
    return true;
}

NSString *status() {
    const std::vector<Region> &r = regions();
    if (r.empty()) return T(@"None downloaded yet.");
    uint64_t total = 0;
    std::string names;
    for (const Region &x : r) {
        total += x.bytes;
        names += (names.empty() ? "" : "; ") + trf("{region} (zoom {zoom}, {size}, build {date})", {{"region", x.name}, {"zoom", std::to_string(x.maxZoom)},
                                                                                                {"size", bytesText(x.bytes)}, {"date", buildDate(x.build)}});
    }
    return @(trf("{regions}, {size}: {list}.", {{"regions", adifhost::plural(r.size(), "region")}, {"size", bytesText(total)}, {"list", names}}).c_str());
}

bool busy() { return job.checking || job.downloading; }

bool checked(const std::string &choice, int zoom) { return job.checked && !job.downloading && job.choice == choice && job.zoom == zoom; }

void stop() {
    ++job.generation;
    bool was = job.downloading || job.checking;
    clearDownload();
    job.checking = false;
    job.checked = false;
    void (^finished)(BOOL, NSString *) = job.finished;
    job.finished = nil;
    void (^checkDone)(BOOL, NSString *) = job.checkDone;  // a check's caller is told as a download's is
    job.checkDone = nil;
    if (was && finished) finished(NO, T(@"Stopped. Nothing was kept."));
    if (checkDone) checkDone(NO, T(@"Stopped. Nothing was kept."));
}

void check(const std::string &choice, int zoom, void (^done)(BOOL ok, NSString *message)) {
    if (busy()) return done(NO, T(@"A download is under way; stop it first."));
    if (mapsDir().empty()) return done(NO, T(@"Nextpad++ has no plugin settings folder to keep maps in."));
    Area where;
    if (!area(choice, &where)) return done(NO, choice == "view" ? T(@"Open the Map first, and show the area you want.") : T(@"That region isn't known."));
    // About how many tiles at the top zoom (the region's box): too many for one file is refused.
    double tilesAcross = (pm::tileX(where.bounds[2], zoom) - pm::tileX(where.bounds[0], zoom) + 1) *
                         (pm::tileY(where.bounds[1], zoom) - pm::tileY(where.bounds[3], zoom) + 1);
    if (tilesAcross > 4e6)
        return done(NO, @(trf("{region} is too large for this much detail (some {tiles} tiles): choose less detail, or a smaller region (a state, "
                              "or the area shown on the Map).",
                              {{"region", where.name}, {"tiles", grouped((uint64_t)tilesAcross)}})
                              .c_str()));
    unsigned gen = ++job.generation;
    job.choice = choice, job.zoom = zoom, job.where = where;
    job.checking = true, job.checked = false;
    job.checkDone = done;
    void (^end)(BOOL, NSString *) = ^(BOOL ok, NSString *message) {
        if (gen != job.generation) return;
        job.checking = false;
        job.checked = ok;
        job.checkDone = nil;
        done(ok, message);
    };
    ui::after(kCheckLimit, nil, ^(NSTimer *) {
        if (gen != job.generation || !job.checking) return;
        end(NO, T(@"Protomaps didn't answer in time. Try Check Size again later."));
        ++job.generation;  // what is still on its way is ignored
        for (NSURLSessionTask *t in job.tasks) [t cancel];
        [job.tasks removeAllObjects];
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        // The tiles and the extract made from them, both here: the extract's index of the tiles is built off the main thread too.
        auto *extract = new pm::Extract(pm::coveringTiles(where.rings, 0, zoom), where.bounds);
        dispatch_async(dispatch_get_main_queue(), ^{
            std::unique_ptr<pm::Extract> made(extract);
            if (gen != job.generation) return;
            job.extract = std::move(made);
            track(ADIFFetchFile([NSURL URLWithString:@(kBuilds)], ^(NSData *body, NSString *error) {
                if (gen != job.generation) return;
                // The newest build: keys "YYYYMMDD.pmtiles", nothing else accepted.
                NSArray *list = body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
                NSString *newest = nil;
                for (id e in [list isKindOfClass:NSArray.class] ? list : @[]) {
                    NSString *key = [e isKindOfClass:NSDictionary.class] ? e[@"key"] : nil;
                    if (![key isKindOfClass:NSString.class] || key.length != 16 || ![key hasSuffix:@".pmtiles"]) continue;
                    if ([[key substringToIndex:8] rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound)
                        continue;
                    if (!newest || [key compare:newest] == NSOrderedDescending) newest = key;
                }
                if (!newest) return end(NO, error ? TF(@"Protomaps' list of builds: {why}", @{@"why" : error}) : T(@"Protomaps' list of builds had none."));
                job.build = [newest substringToIndex:8].UTF8String;
                job.url = [NSURL URLWithString:[@(kBuildBase) stringByAppendingString:newest]];
                job.etag = nil;
                track(ADIFFetchRange(job.url, 0, pm::kFirstBytes, nil, ^(NSData *first, NSString *etag, NSString *err) {
                    if (gen != job.generation) return;
                    std::string why;
                    if (err || !job.extract->start(std::string_view((const char *)first.bytes, first.length), &why))
                        return end(NO, err ?: TF(@"Protomaps' build: {why}", @{@"why" : @(why.c_str())}));
                    if (job.extract->source().tileType != pm::kMvt) return end(NO, T(@"Protomaps' build isn't vector tiles."));
                    job.etag = etag;
                    pm::Range m = job.extract->metadataRange();
                    track(ADIFFetchRange(job.url, m.offset, m.length, job.etag, ^(NSData *meta, NSString *, NSString *err2) {
                        if (gen != job.generation) return;
                        std::string why2;
                        if (err2 || !job.extract->metadata(std::string_view((const char *)meta.bytes, meta.length), &why2))
                            return end(NO, err2 ?: @(why2.c_str()));
                        readDirectories(gen, ^(BOOL ok, NSString *message) {
                            if (!ok) return end(NO, message);
                            job.total = job.extract->tileBytes();
                            if (job.extract->tileCount() == 0) return end(NO, @(trf("Protomaps' build has no map tiles for {region}.", {{"region", where.name}}).c_str()));
                            std::string level;
                            for (const Level &l : levels())
                                if (l.zoom == zoom) level = tr(l.title);
                            end(YES, @(trf("{region}, {level}: {size} ({tiles} map tiles) from Protomaps' OpenStreetMap build of {date}. Press "
                                           "Download to fetch it.",
                                           {{"region", where.name}, {"level", level}, {"size", bytesText(job.total)},
                                            {"tiles", grouped(job.extract->tileCount())}, {"date", buildDate(job.build)}})
                                           .c_str()));
                        });
                    }));
                }));
            }));
        });
    });
}

void download(void (^progress)(NSString *message), void (^done)(BOOL ok, NSString *message)) {
    if (!job.checked || job.downloading || !job.extract) return done(NO, T(@"Check Size first."));
    std::string dir = mapsDir();
    [[NSFileManager defaultManager] createDirectoryAtPath:@(dir.c_str()) withIntermediateDirectories:YES attributes:nil error:nil];
    NSNumber *free = [[NSFileManager defaultManager] attributesOfFileSystemForPath:@(dir.c_str()) error:nil][NSFileSystemFreeSize];
    if (free && free.unsignedLongLongValue < job.total + (200ull << 20))  // the region, and room to spare
        return done(NO, @(trf("Not enough free disk space: {region} needs {size}, and {free} is free.",
                              {{"region", job.where.name}, {"size", bytesText(job.total)}, {"free", bytesText(free.unsignedLongLongValue)}})
                              .c_str()));
    job.partial = [NSString stringWithFormat:@"%s/.download-%@.partial", dir.c_str(), NSUUID.UUID.UUIDString];
    if (![[NSFileManager defaultManager] createFileAtPath:job.partial contents:nil attributes:nil] ||
        !(job.out = [NSFileHandle fileHandleForWritingAtPath:job.partial])) {
        job.partial = nil;
        return done(NO, T(@"Couldn't create the map file in the plugin's settings folder."));
    }
    std::string head = job.extract->head();
    [job.out writeData:[NSData dataWithBytes:head.data() length:head.size()]];
    job.ranges = job.extract->dataRanges();
    job.next = job.written = 0;
    job.done = 0;
    job.downloading = true;
    job.progress = progress;
    job.finished = done;
    if (job.ranges.empty()) return finish();
    progress(@(trf("Downloading {region}: {size}…", {{"region", job.where.name}, {"size", bytesText(job.total)}}).c_str()));
    pump();
}

}  // namespace mapdetail
