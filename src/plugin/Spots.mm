#import "Spots.h"
#import "L10n.h"
#import "Lookup.h"
#import "Network.h"
#import "PluginHost.h"
#import "Foundation/Strings.h"

#import <Network/Network.h>

#include "adif_edit.h"
#include "adif_geo.h"
#include "adif_programs.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <cmath>
#include <ctime>
#include <map>
#include <memory>

NSString *const ADIFSpotsChangedNotification = @"ADIFSpotsChanged";

using namespace adifhost;

namespace {

std::string upperText(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

// A JSON value as printable ASCII text, at most `limit` characters.
std::string jsonText(NSDictionary *d, NSString *key, size_t limit = 120) {
    id v = d[key];
    NSString *s = [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : nil;
    std::string out;
    for (char c : (s ? ADIFStd(s) : std::string()))
        if (c >= 32 && c < 127 && out.size() < limit) out.push_back(c);
    return out;
}

bool jsonNumber(NSDictionary *d, NSString *key, double *out) {
    id v = d[key];
    if (![v isKindOfClass:NSNumber.class]) return false;
    double x = [v doubleValue];
    if (!std::isfinite(x)) return false;
    *out = x;
    return true;
}

NSString *agent() {
    return [NSString stringWithFormat:@"ADIF Lint/%s (Nextpad++ plugin; https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)", ADIFLINT_VERSION];
}

}  // namespace

adif::Spot ADIFSpotholeSpot(NSDictionary *d, long long *received) {
    adif::Spot sp;
    sp.source = adif::SpotSource::Spothole;
    sp.activator = upperText(jsonText(d, @"dx_call", 20));
    double hz = 0;
    if (sp.activator.empty() || !jsonNumber(d, @"freq", &hz) || !(hz > 0)) return adif::Spot();
    sp.khz = adif::spotKhz(hz);
    if (adif::khzToMHz(sp.khz).empty()) return adif::Spot();
    double t = 0;
    sp.epoch = jsonNumber(d, @"time", &t) && t > 0 ? (long long)t : adif::spotEpoch(jsonText(d, @"time_iso", 40));
    sp.time = adif::spotTime(sp.epoch);
    sp.mode = upperText(jsonText(d, @"mode", 12));
    NSArray *acts = [d[@"activities"] isKindOfClass:NSArray.class] ? d[@"activities"] : @[];
    if (acts.count && [acts[0] isKindOfClass:NSString.class]) sp.program = jsonText(@{@"a" : acts[0]}, @"a", 30);
    NSArray *refs = [d[@"activity_refs"] isKindOfClass:NSArray.class] ? d[@"activity_refs"] : @[];
    for (id r in refs) {
        if (![r isKindOfClass:NSDictionary.class]) continue;
        std::string ref = upperText(jsonText(r, @"id", 30));
        if (ref.empty()) continue;
        sp.refs.push_back(ref);
        if (sp.park.empty()) sp.park = jsonText(r, @"name");
        if (sp.grid.empty()) sp.grid = jsonText(r, @"grid", 10);
    }
    bool good = [d[@"dx_location_good"] isEqual:@YES];
    if (sp.grid.empty() && good) sp.grid = jsonText(d, @"dx_grid", 10);
    double lat = 0, lon = 0;
    if (jsonNumber(d, @"dx_latitude", &lat) && jsonNumber(d, @"dx_longitude", &lon))
        sp.placeGiven = true, sp.placeExact = good, sp.lat = lat, sp.lon = lon;
    if (jsonNumber(d, @"de_latitude", &lat) && jsonNumber(d, @"de_longitude", &lon)) sp.spotterPlaceGiven = true, sp.spotterLat = lat, sp.spotterLon = lon;
    sp.spotterGrid = jsonText(d, @"de_grid", 10);
    sp.reference = sp.refs.empty() ? "" : sp.refs[0] + (sp.refs.size() > 1 ? " +" + std::to_string(sp.refs.size() - 1) : "");
    sp.location = jsonText(d, @"source", 20);  // Spothole's source: Cluster, RBN, POTA...
    sp.spotter = upperText(jsonText(d, @"de_call", 20));
    sp.comments = jsonText(d, @"comment");
    sp.hasSnr = adif::commentReport(sp.comments, &sp.snr);  // an RBN spot's "20 dB"
    sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
    std::string id = jsonText(d, @"id", 80);
    sp.key = id.empty() ? sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode : id;
    if (received) *received = jsonNumber(d, @"received_time", &t) && t > 0 ? (long long)t : 0;
    return sp;
}

namespace spotfeeds {

// The nodes as the lists give them, read 2026-11-07: NG3K's (www.ng3k.com/Misc/cluster.html, updated 31 July 2026: "a
// representative selection of normally reliable and consistent nodes", every one logging in with a callsign, none with a
// password) and DXCluster.info's (www.dxcluster.info/telnet/index.php, updated 7 November 2026), and the nodes' own pages.
// Where the two lists disagree on a host, it is left out. Neither list says whether a node is up.
const Node kNodes[] = {
    // DXSpider wiki, How to connect (edited 2025-02-11); NG3K: "Full RBN feed available... HamClocks welcome".
    {"G1FEF-2", "dxc.hamserve.uk", 7300, "DXSpider", N_("UK; the full RBN feed (set/skimmer)"), true},
    {"G6NHU-2", "dxspider.co.uk", 7300, "DXSpider", N_("UK (Essex); an RBN feed"), true},
    // Spothole's telnet help (read 2026-10-19): its own DXSpider node.
    {"SPOTHOLE", "spothole.app", 7300, "DXSpider", N_("Spothole's node; set/xota adds its programs' spots"), true},
    {"K1TTT", "k1ttt.net", 7373, "AR-Cluster", N_("Peru MA; the Yankee Clipper Contest Club's network"), true},
    {"N2WQ", "cluster.n2wq.com", 7373, "CC Cluster", N_("Westport CT"), true},
    {"WB3FFV", "dxc.wb3ffv.us", 7300, "DXSpider", N_("Abingdon MD; RBN"), true},
    {"W3LPL", "w3lpl.net", 7373, "AR-Cluster", N_("Glenwood MD; CW Skimmer"), true},
    {"W4MYA", "dxc.w4mya.us", 7373, "CC Cluster", N_("Bumpass VA; set/skimmer, set/ft8 and set/ft4 turn those spots on"), true},
    {"K4ZR", "k4zr.no-ip.org", 7300, "DXSpider", N_("Alabama"), true},
    {"W9PA", "dxc.w9pa.net", 7373, "AR-Cluster", N_("Indiana; RBN, CW Skimmer"), true},
    {"AE5E", "dxspots.com", 7300, "CC Cluster", N_("Thief River Falls MN"), true},
    {"NC7J", "dxc.nc7j.com", 7373, "AR-Cluster", N_("Syracuse UT; CW and RTTY Skimmer"), true},
    {"N6WS-6", "n6ws.no-ip.org", 7300, "DXSpider", N_("California; spots from everywhere"), true},
    {"VE4CDX", "dx.radiosport.ca", 7373, "AR-Cluster", N_("CanAm Contest Club; RBN"), true},
    // cluster.f5len.org/index.php?p=about (read 2026-11-07): "A telnet access is available at dxcluster.f5len.org on port 7373".
    {"F5LEN-7", "dxcluster.f5len.org", 7373, "DXSpider", N_("France; down Mondays 04:00-04:10 CET"), true},
    // iz3mez.it, DXC accesso telnet (read 2026-11-07): a callsign alone reads spots; posting needs the sysop's password.
    {"IZ3MEZ-8", "cluster.iz3mez.it", 8000, "DXSpider", N_("Italy; spots only: posting needs a password from its sysop"), false},
    // rustycluster.com (updated 27 November 2025): G5GDX Radio Club's nodes; registering on the site lets you spot.
    {"G5GDX", "dx1.g5gdx.com", 7300, "DXSpider", N_("UK; register at rustycluster.com to post spots"), false},
};
const size_t kNodeCount = sizeof kNodes / sizeof kNodes[0];

// What each software documents for choosing spots. CC Cluster: the W4MYA row of NG3K's list ("set/skimmer
// set/noskimmer set/ft4 set/noft4 set/ft8 set/noft8"); DXSpider: its User Command Reference (wiki.dxcluster.org, edited
// 17 July 2025) and its RBN page (RBN.mojo, edited 8 February 2025: set/skimmer, unset/skimmer, accept/rbn, reject/rbn).
// The RBN's own servers (telnet.reversebeacon.net 7000, 7001) "have no filtering features" and are meant for clusters to
// connect to, end users connecting to those (its Telnet servers page, read 2026-11-07): so it isn't in the list, and
// skimmer spots come through a node.
const NodeCommand kNodeCommands[] = {
    {"CC Cluster", "set/skimmer", N_("skimmer (RBN) spots on")},
    {"CC Cluster", "set/noskimmer", N_("skimmer (RBN) spots off")},
    {"CC Cluster", "set/ft8", N_("FT8 spots on")},
    {"CC Cluster", "set/noft8", N_("FT8 spots off")},
    {"CC Cluster", "set/ft4", N_("FT4 spots on")},
    {"CC Cluster", "set/noft4", N_("FT4 spots off")},
    {"DXSpider", "set/skimmer", N_("skimmer (RBN) spots on, where the node offers them")},
    {"DXSpider", "unset/skimmer", N_("skimmer (RBN) spots off")},
    {"DXSpider", "accept/rbn", N_("RBN spots: accept (its filter)")},
    {"DXSpider", "reject/rbn", N_("RBN spots: reject (its filter)")},
    {"DXSpider", "enable/ftx", N_("FT8 and FT4 spots on")},
    {"DXSpider", "disable/ftx", N_("FT8 and FT4 spots off")},
    {"DXSpider", "set/dxgrid", N_("the spotted station's grid in each spot")},
    // AR-Cluster 6, as DXLab's wiki gives it (Collecting Spots from the RBN, edited 2025-01-19): its own manual couldn't be read.
    {"AR-Cluster", "set dx filter not skimmer", N_("skimmer (RBN) spots off")},
};
const size_t kNodeCommandCount = sizeof kNodeCommands / sizeof kNodeCommands[0];

std::string ClusterNode::label() const {
    if (!name.empty()) return name;
    return port > 0 ? host + ":" + std::to_string(port) : host;
}

bool Config::cluster() const {
    return std::any_of(clusters.begin(), clusters.end(), [](const ClusterNode &n) { return n.on; });
}

int Config::postingNode() const {
    for (size_t k = 0; k < clusters.size(); ++k)
        if (clusters[k].on && clusters[k].post) return (int)k;
    return -1;
}

const char *const kPostUnconfirmed = N_("sent, not confirmed: the node didn't echo it within 10 seconds");

namespace {

constexpr double kSpotholeEvery = 120;  // Spothole reads POTA every 2 minutes; asking faster gains nothing
constexpr double kSpotholeLowPower = 300;  // the Portable style: every 5 minutes
double spotholeEvery() { return lowPower() ? kSpotholeLowPower : kSpotholeEvery; }
constexpr double kSpotholeRefresh = 60;  // Refresh asks Spothole again at most once a minute
constexpr long long kPskEvery = 300;    // PSKReporter: "no more often than once every five minutes"
constexpr long long kPskGridWindow = 1800;  // around a square: the last half hour (an hour can be 1,500 reports)
constexpr long long kKeep = 86400;      // spots older than a day go (the longest the Map's age filter shows)
constexpr long long kPskWindow = 3600;  // PSKReporter's callsign query: the last hour (the live feed brings the rest)
const int kRetry[] = {15, 30, 60, 120, 300, 600};  // seconds before reconnecting a cluster, one step each failure

// A DX cluster node's connection: one a node that is on, while the Spots layer shows.
struct Link {
    ClusterNode node;  // as Settings had it when it started
    nw_connection_t conn = nil;
    int generation = 0;
    adif::TelnetLines telnet;
    bool loginSent = false, stopped = false;
    double connectedAt = 0, loginAt = 0;
    int failures = 0;
    NSTimer *retry = nil, *loginTimer = nil;
    std::string status;
    bool trouble = false;
    size_t spots = 0;
    // Posting a spot: the command's call, and what to tell when the node answers.
    std::string postCall;
    void (^postDone)(bool, const std::string &) = nil;
    NSTimer *postTimer = nil;
};
using LinkRef = std::shared_ptr<Link>;  // the blocks keep it alive; its generation says whether it still counts

struct {
    bool wanted = false;
    adif::SpotList list{5000};
    NSTimer *prune = nil;
    bool notifyQueued = false;
    id offlineObserver = nil, slowObserver = nil;
    // Spothole
    NSTimer *spotholeTimer = nil;
    bool spotholeBusy = false;
    double spotholeAsked = 0;
    long long receivedSince = 0;
    std::vector<std::string> programs;
    std::string spotholeStatus;
    long long updated = 0;  // when a feed last brought spots (lastUpdate)
    // A source in trouble (troubled()): its last request failed, or a node is down.
    bool spotholeTrouble = false, pskTrouble = false, clubsotaTrouble = false;
    // DX cluster nodes, in Settings' order
    std::vector<LinkRef> links;
    std::map<std::string, std::string> lastStatus;  // a node's last status by id, for Settings while it isn't running
    // ClubsOTA's spots
    NSTimer *clubsotaTimer = nil;
    bool clubsotaBusy = false;
    std::string clubsotaStatus;
    // PSKReporter
    std::string homeGrid, focusCall;
    NSTimer *pskTimer = nil;
    bool pskBusy = false;
    std::string pskStatus;
    // PSKReporter's live MQTT feed (mqtt.pskreporter.info)
    nw_connection_t mqtt = nil;
    int mqttGeneration = 0;
    adif::MqttPackets mqttIn;
    bool mqttUp = false, mqttSubscribed = false, pskBackfilled = false;
    int mqttFailures = 0;
    size_t mqttReports = 0;
    NSTimer *mqttPing = nil, *mqttRetry = nil;
    std::string mqttStatus, mqttMe;
    adif::PskArea pskArea;  // the state or section region the reports are kept to (Reports: 2 and 3); empty otherwise
    // WSJT-X on this Mac (the Monitor's UDP listener): what it decodes
    adif::WsjtxHeard wsjtx;
    size_t wsjtxSpots = 0;
    long long wsjtxLast = 0;
} f;

void changed() {
    if (f.notifyQueued) return;
    f.notifyQueued = true;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC / 2)), dispatch_get_main_queue(), ^{
        f.notifyQueued = false;
        [[NSNotificationCenter defaultCenter] postNotificationName:ADIFSpotsChangedNotification object:nil];
    });
}

// The callsign a node is logged in with: its own login, else Your Station's.
std::string myCall(const std::string &login) {
    std::string call = upperText(login.empty() ? setting("stationCall") : login);
    call.erase(std::remove_if(call.begin(), call.end(), [](char ch) { return ch == ' '; }), call.end());
    return call;
}

// ── Spothole ──

void spotholeFetch() {
    if (f.spotholeBusy) return;
    Config c = config();
    if (!c.spotholePrograms && !c.spotholeDx) {
        f.spotholeStatus = tr("Spothole: neither its programs' spots nor plain DX spots are chosen (Settings, Spot Sources).");
        return changed();
    }
    double now = CFAbsoluteTimeGetCurrent();
    if (f.spotholeAsked > 0 && now - f.spotholeAsked < spotholeEvery() - 5) return;
    f.spotholeBusy = true;
    f.spotholeAsked = now;
    bool wantPrograms = c.spotholePrograms, wantDx = c.spotholeDx;
    void (^fetch)(void) = ^{
        std::string csv;
        if (wantPrograms)
            for (const std::string &p : f.programs) csv += (csv.empty() ? "" : ",") + p;
        if (wantDx) csv += std::string(csv.empty() ? "" : ",") + "NO_ACTIVITY";  // plain DX spots: the clusters and the RBN Spothole reads
        ADIFFetchSpotholeMapSpots(agent(), ADIFString(csv), f.receivedSince, kKeep, ^(NSArray<NSDictionary *> *list, NSString *error) {
            f.spotholeBusy = false;
            if (!f.wanted) return;
            if (error) {
                f.spotholeStatus = trf("Spothole: {why}", {{"why", ADIFStd(error)}});
                f.spotholeTrouble = true;
                changed();
                return;
            }
            size_t n = 0;
            for (NSDictionary *d in list) {
                long long received = 0;
                adif::Spot sp = ADIFSpotholeSpot(d, &received);
                if (sp.activator.empty() || adif::equalsNoCase(sp.program, "SOTA") || adif::equalsNoCase(sp.location, "SOTA")) continue;
                f.receivedSince = std::max(f.receivedSince, received);
                f.list.add(std::move(sp));
                ++n;
            }
            f.spotholeTrouble = false;
            f.spotholeStatus = trp("Spothole: {n} new spot at {time} UTC (every 2 minutes)", "Spothole: {n} new spots at {time} UTC (every 2 minutes)",
                                   (long long)n, {{"time", utcNow("%H:%M")}});
            f.updated = (long long)time(nullptr);
            changed();
        });
    };
    if (!wantPrograms || !f.programs.empty()) return fetch();  // plain DX spots alone need no list of programs
    ADIFFetchSpotholePrograms(agent(), ^(NSArray<NSDictionary *> *programs, NSString *error) {
        if (error) {
            f.spotholeBusy = false;
            f.spotholeStatus = trf("Spothole: {why}", {{"why", ADIFStd(error)}});
            changed();
            return;
        }
        for (NSDictionary *a in programs) {
            std::string name = jsonText(a, @"name", 40), type = jsonText(a, @"activity_type", 20);
            if (adif::spotholeProgramWanted(name, type, [a[@"has_refs"] isEqual:@YES]) || name == "POTA" || name == "WWFF")
                f.programs.push_back(name);
        }
        fetch();
    });
}

// ── DX cluster nodes: each its own connection, logged in with your callsign ──

void clusterConnect(const LinkRef &L);

std::string nodeName(const Link &L) { return L.node.name.empty() ? L.node.host + ":" + std::to_string(L.node.port) : L.node.name; }

void setLinkStatus(Link &L, const std::string &text, bool trouble) {
    L.status = text;
    L.trouble = trouble;
    f.lastStatus[L.node.id] = text;
    changed();
}

void clusterSend(Link &L, const std::string &bytes) {
    if (!L.conn || bytes.empty()) return;
    dispatch_data_t data = dispatch_data_create(bytes.data(), bytes.size(), dispatch_get_main_queue(), DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(L.conn, data, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t) {});
}

void clusterClose(Link &L) {
    ++L.generation;
    if (L.postDone) {
        auto d = L.postDone;
        L.postDone = nil;
        [L.postTimer invalidate], L.postTimer = nil;
        d(false, tr("the connection closed"));
    }
    if (L.conn) nw_connection_cancel(L.conn);
    L.conn = nil;
    [L.retry invalidate], L.retry = nil;
    [L.loginTimer invalidate], L.loginTimer = nil;
}

// The connection ended: try again later, a step longer each time it fails soon after starting.
void clusterLost(const LinkRef &L, const std::string &why) {
    clusterClose(*L);
    if (!f.wanted || L->stopped) return;
    if (L->connectedAt > 0 && CFAbsoluteTimeGetCurrent() - L->connectedAt > 300) L->failures = 0;
    int wait = kRetry[std::min<size_t>((size_t)L->failures, sizeof kRetry / sizeof kRetry[0] - 1)];
    ++L->failures;
    setLinkStatus(*L, trf("DX cluster: {why}; trying again in {n} s.", {{"why", why}, {"n", std::to_string(wait)}}), true);
    LinkRef keep = L;
    L->retry = [NSTimer scheduledTimerWithTimeInterval:wait repeats:NO block:^(NSTimer *) {
        keep->retry = nil;
        clusterConnect(keep);
    }];
}

// Stop for good (until Settings change): the node refused the login or wants a password.
void clusterStop(Link &L, const std::string &why) {
    clusterClose(L);
    L.stopped = true;
    setLinkStatus(L, why, true);
}

void clusterLogin(Link &L) {
    if (L.loginSent || !L.conn) return;
    std::string call = myCall(L.node.login);
    L.loginSent = true;
    L.loginAt = CFAbsoluteTimeGetCurrent();
    L.telnet.clearPending();  // the prompt is answered
    [L.loginTimer invalidate], L.loginTimer = nil;
    clusterSend(L, call + "\r\n");
    const std::string &cmds = L.node.commands;
    for (size_t b = 0; b <= cmds.size();) {  // the commands after logging in, ";" between
        size_t e = cmds.find(';', b);
        if (e == std::string::npos) e = cmds.size();
        std::string cmd = cmds.substr(b, e - b);
        while (!cmd.empty() && cmd.front() == ' ') cmd.erase(cmd.begin());
        while (!cmd.empty() && cmd.back() == ' ') cmd.pop_back();
        if (!cmd.empty()) clusterSend(L, cmd + "\r\n");
        b = e + 1;
    }
    setLinkStatus(L, trf("DX cluster: connected to {node} as {call}.", {{"node", L.node.host + ":" + std::to_string(L.node.port)}, {"call", call}}), false);
}

void clusterRead(Link &L, const std::string &bytes) {
    std::vector<std::string> lines;
    std::string reply;
    L.telnet.feed(bytes, &lines, &reply);
    clusterSend(L, reply);
    long long now = (long long)time(nullptr);
    bool loggingIn = !L.loginSent || CFAbsoluteTimeGetCurrent() - L.loginAt < 10;  // a refusal comes right after the call
    std::string node = L.node.host + ":" + std::to_string(L.node.port);
    size_t added = 0;
    for (const std::string &line : lines) {
        if (loggingIn) {
            adif::ClusterPrompt p = adif::clusterPrompt(line);
            if (p == adif::ClusterPrompt::Refused)
                return clusterStop(L, trf("DX cluster: {node} refused the login: {line}", {{"node", node}, {"line", line}}));
            if (p == adif::ClusterPrompt::Password)
                return clusterStop(L, trf("DX cluster: {node} asks for a password; ADIF Lint doesn't log in with one. Choose another node in Settings.",
                                          {{"node", node}}));
            if (p == adif::ClusterPrompt::Login && !L.loginSent) clusterLogin(L);
        }
        if (L.postDone) {  // a spot posted: the node's echo of it, or a refusal
            adif::ClusterPostAnswer a = adif::clusterPostAnswer(line, myCall(L.node.login), L.postCall, now);
            if (a != adif::ClusterPostAnswer::None) {
                auto done = L.postDone;
                L.postDone = nil;
                [L.postTimer invalidate], L.postTimer = nil;
                done(a == adif::ClusterPostAnswer::Accepted, line);
            }
        }
        adif::Spot sp;
        if (!adif::parseClusterSpot(line, now, &sp)) continue;
        if (L.node.noSkimmer && sp.spotter.size() > 2 && sp.spotter.compare(sp.spotter.size() - 2, 2, "-#") == 0) continue;  // a skimmer's
        f.list.add(std::move(sp)), ++added;
    }
    if (!L.loginSent) {
        adif::ClusterPrompt p = adif::clusterPrompt(L.telnet.pending());
        if (p == adif::ClusterPrompt::Login) clusterLogin(L);
        else if (p == adif::ClusterPrompt::Password)
            return clusterStop(L, trf("DX cluster: {node} asks for a password; ADIF Lint doesn't log in with one. Choose another node in Settings.",
                                      {{"node", node}}));
    }
    if (added) {
        L.spots += added;
        f.updated = (long long)time(nullptr);
        changed();
    }
}

void clusterReceive(const LinkRef &L, nw_connection_t conn, int gen) {
    LinkRef keep = L;
    nw_connection_receive(conn, 1, 65536, ^(dispatch_data_t content, nw_content_context_t, bool complete, nw_error_t error) {
        if (gen != keep->generation) return;
        if (content) {
            __block std::string bytes;
            dispatch_data_apply(content, ^bool(dispatch_data_t, size_t, const void *buffer, size_t size) {
                bytes.append((const char *)buffer, size);
                return true;
            });
            clusterRead(*keep, bytes);
            if (gen != keep->generation) return;  // stopped while reading
        }
        if (error || complete) {
            std::string why = error ? trf("the connection ended (error {n})", {{"n", std::to_string(nw_error_get_error_code(error))}})
                                    : tr("the node closed the connection");
            return clusterLost(keep, why);
        }
        clusterReceive(keep, conn, gen);
    });
}

void clusterConnect(const LinkRef &L) {
    if (lowPower()) return;  // Portable: no connection kept open (restart says so)
    const ClusterNode &n = L->node;
    std::string call = myCall(n.login);
    if (n.host.empty() || n.port <= 0 || n.port > 65535)
        return setLinkStatus(*L, trf("DX cluster: {node} needs a host and port (Settings, Spot Sources).", {{"node", nodeName(*L)}}), true);
    if (call.empty())
        return setLinkStatus(*L, tr("DX cluster: it logs in with your callsign: add it in Settings (Your Station)."), true);
    clusterClose(*L);
    int gen = L->generation;
    L->telnet = adif::TelnetLines(1024);
    L->loginSent = false;
    L->connectedAt = 0;
    std::string node = n.host + ":" + std::to_string(n.port);
    setLinkStatus(*L, trf("DX cluster: connecting to {node}...", {{"node", node}}), false);
    nw_endpoint_t endpoint = nw_endpoint_create_host(n.host.c_str(), std::to_string(n.port).c_str());
    nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, ^(nw_protocol_options_t tcp) {
        nw_tcp_options_set_connection_timeout(tcp, 20);
        nw_tcp_options_set_enable_keepalive(tcp, true);
    });
    nw_connection_t conn = nw_connection_create(endpoint, params);
    L->conn = conn;
    nw_connection_set_queue(conn, dispatch_get_main_queue());
    LinkRef keep = L;
    nw_connection_set_state_changed_handler(conn, ^(nw_connection_state_t state, nw_error_t error) {
        if (gen != keep->generation) return;
        if (state == nw_connection_state_ready) {
            keep->connectedAt = CFAbsoluteTimeGetCurrent();
            setLinkStatus(*keep, trf("DX cluster: connected to {node}, logging in...", {{"node", node}}), false);
            clusterReceive(keep, conn, gen);
            // No prompt seen in 15 s (a node that words it its own way): send the callsign anyway.
            keep->loginTimer = [NSTimer scheduledTimerWithTimeInterval:15 repeats:NO block:^(NSTimer *) {
                keep->loginTimer = nil;
                if (gen == keep->generation) clusterLogin(*keep);
            }];
        } else if (state == nw_connection_state_failed || state == nw_connection_state_waiting) {
            clusterLost(keep, error ? trf("couldn't connect to {node} (error {n})", {{"node", node}, {"n", std::to_string(nw_error_get_error_code(error))}})
                                    : trf("couldn't connect to {node}", {{"node", node}}));
        }
    });
    nw_connection_start(conn);
}

// The node New QSO's Spot when logging posts to: the first, in Settings' order, that takes your spots (Used for spotting
// in Settings), while it is logged in; none while it isn't (the next isn't tried: you chose this one).
LinkRef postingLink() {
    Config c = config();  // the order as Settings has it now (dragging doesn't reconnect the nodes)
    int k = c.postingNode();
    if (k < 0) return nullptr;
    for (const LinkRef &L : f.links)
        if (L->node.id == c.clusters[(size_t)k].id) return L->conn && L->loginSent && !L->stopped ? L : nullptr;
    return nullptr;
}

// ── ClubsOTA's spots (public; its own and the RBN's, or its whole board) ──

constexpr double kClubsotaEvery = 60;  // its POTA spots are cached for a minute there (meta.cache_ttl_seconds)

void clubsotaFetch() {
    if (f.clubsotaBusy) return;
    Config c = config();
    f.clubsotaBusy = true;
    ADIFClubsotaGet(agent(), c.clubsotaBoard ? @"/spots/board" : @"/spots", NO, ^(NSInteger status, NSString *body, NSString *error) {
        f.clubsotaBusy = false;
        if (!f.wanted) return;
        std::vector<adif::Spot> spots;
        std::string why;
        if (error || status != 200 || !adif::parseClubsotaSpots(ADIFStd(body), &spots, &why)) {
            if (error) why = ADIFStd(error);
            else if (status != 200 && (why.empty() || why == "not a ClubsOTA reply")) why = "HTTP " + std::to_string(status);
            f.clubsotaStatus = trf("ClubsOTA: {why}", {{"why", why}});
            f.clubsotaTrouble = true;
            return changed();
        }
        size_t n = spots.size();
        f.list.replace(adif::SpotSource::ClubsOTA, std::move(spots));
        f.clubsotaTrouble = false;
        f.clubsotaStatus = trp("ClubsOTA: {n} spot at {time} UTC (every minute)", "ClubsOTA: {n} spots at {time} UTC (every minute)", (long long)n,
                               {{"time", utcNow("%H:%M")}});
        f.updated = (long long)time(nullptr);
        changed();
    });
}

// ── PSKReporter ──

// The callsign PSKReporter is asked about: the Map's Only spots of, else Settings', else Your
// Station's; never the cluster's login.
std::string pskCall(const Config &c) {
    std::string call = upperText(!f.focusCall.empty() ? f.focusCall : c.pskCall.empty() ? setting("stationCall") : c.pskCall);
    call.erase(std::remove_if(call.begin(), call.end(), [](char ch) { return ch == ' '; }), call.end());
    return call;
}

void mqttStart();

std::string homeGrid() { return upperText(setting("stationGrid").empty() ? f.homeGrid : setting("stationGrid")); }

// Reports: 2 an ARRL section's region, 3 a state; what Settings names, else where Your Station's grid is.
bool pskByArea(const Config &c) { return c.pskQuery >= 2; }

adif::PskArea pskAreaOf(const Config &c) {
    std::string named = upperText(c.pskArea), home = adif::pskStateOfGrid(homeGrid());
    named.erase(std::remove_if(named.begin(), named.end(), [](char ch) { return ch == ' '; }), named.end());
    return c.pskQuery == 3 ? adif::pskAreaForState(named.empty() ? home : named) : adif::pskAreaForSection(named, home);
}

std::string pskAreaLabel(const Config &c) {
    std::string named = upperText(c.pskArea);
    if (!named.empty()) return c.pskQuery == 3 ? named : trf("the region of {section}", {{"section", named}});
    return c.pskQuery == 3 ? adif::pskStateOfGrid(homeGrid()) : tr("your ARRL region");
}

void pskFetch() {
    if (f.pskBusy) return;
    if (f.mqttUp && f.pskBackfilled) return;  // the live feed brings every report; the query only fills in what came before
    Config c = config();
    std::string call = pskCall(c);
    bool byArea = pskByArea(c), around = c.pskQuery == 1 || byArea;
    std::string square = homeGrid().substr(0, 4);
    if (byArea) {
        f.pskArea = pskAreaOf(c);
        if (f.pskArea.empty()) {
            f.pskStatus = tr("PSKReporter: it asks about a state or an ARRL section: type one in Settings (Spots), or add your grid in Settings (Your Station).");
            f.pskTrouble = true;
            return changed();
        }
        // It can't be asked by state: the square of your station when it is in the area, else the area's first.
        if (std::find(f.pskArea.squares.begin(), f.pskArea.squares.end(), square) == f.pskArea.squares.end()) square = f.pskArea.squares.front();
    }
    double lat, lon;
    if (around && (square.size() < 4 || !adif::gridToLatLon(square, &lat, &lon))) {
        f.pskStatus = tr("PSKReporter: it asks around your grid square: add your grid in Settings (Your Station).");
        f.pskTrouble = true;
        return changed();
    }
    if (!around && call.empty()) {  // (the callsign query)
        f.pskStatus = tr("PSKReporter: it asks who hears your callsign: add it in Settings (Your Station).");
        f.pskTrouble = true;
        return changed();
    }
    long long now = (long long)time(nullptr), last = std::atoll(setting("spotsPskLast").c_str());
    if (last > 0 && last <= now && now - last < kPskEvery) {  // asked less than five minutes ago (the timer tries again)
        if (f.pskStatus.empty())
            f.pskStatus = trf("PSKReporter: asked at most once in 5 minutes; next at {time} UTC.", {{"time", adif::spotTime(last + kPskEvery)}}), changed();
        return;
    }
    setSetting("spotsPskLast", std::to_string(now));
    f.pskBusy = true;
    NSString *url = ADIFString(adif::pskQueryUrl(around ? square : call, around ? adif::PskQuery::Grid : adif::PskQuery::Callsign,
                                                 around ? kPskGridWindow : kPskWindow, c.email));
    ADIFFetchPskReports(agent(), url, ^(NSData *xml, NSString *error) {
        f.pskBusy = false;
        if (!f.wanted) return;
        std::vector<adif::Spot> reports;
        std::string why = error ? ADIFStd(error) : "";
        if (!error && !adif::parsePskReports(std::string_view((const char *)xml.bytes, xml.length), &reports, &why, 2000, call)) error = @"";
        if (error) {
            f.pskStatus = trf("PSKReporter: {why}", {{"why", why}});
            f.pskTrouble = true;
            return changed();
        }
        size_t n = reports.size();
        f.pskTrouble = false;
        f.pskBackfilled = true;
        if (byArea) {
            reports.erase(std::remove_if(reports.begin(), reports.end(), [&](const adif::Spot &r) { return !adif::pskInArea(f.pskArea, r); }), reports.end());
            n = reports.size();
        }
        for (adif::Spot &r : reports) f.list.add(std::move(r));
        f.updated = (long long)time(nullptr);
        f.pskStatus = byArea ? trp("PSKReporter: {n} report in {area} (from the square {grid}) in the last half hour, at {time} UTC; the live feed has the rest",
                                   "PSKReporter: {n} reports in {area} (from the square {grid}) in the last half hour, at {time} UTC; the live feed has the rest",
                                   (long long)n, {{"area", pskAreaLabel(c)}, {"grid", square}, {"time", utcNow("%H:%M")}})
                    : around ? trp("PSKReporter: {n} report around {grid} in the last half hour, at {time} UTC (every 5 minutes)",
                                   "PSKReporter: {n} reports around {grid} in the last half hour, at {time} UTC (every 5 minutes)", (long long)n,
                                   {{"grid", square}, {"time", utcNow("%H:%M")}})
                             : trp("PSKReporter: {n} report of {call} in the last hour, at {time} UTC (every 5 minutes)",
                                   "PSKReporter: {n} reports of {call} in the last hour, at {time} UTC (every 5 minutes)", (long long)n,
                                   {{"call", call}, {"time", utcNow("%H:%M")}});
        // None of your callsign: reports come from transmitting on a digital mode, or from a program
        // that uploads what it hears (WSJT-X User Guide 3.2.0, 6.5 Reporting).
        if (n == 0 && c.pskQuery == 0)
            f.pskStatus += " " + tr("Reports come when you transmit on a digital mode, or when your program uploads what it hears (WSJT-X: "
                                    "Settings, Reporting, Enable PSK Reporter Spotting). Or choose Around my grid square in Settings (Spots).");
        changed();
    });
}

// ── PSKReporter live (MQTT) ──

constexpr const char *kMqttHost = "mqtt.pskreporter.info";
constexpr int kMqttPort = 1884;  // TLS

void mqttSend(const std::string &bytes) {
    if (!f.mqtt || bytes.empty()) return;
    dispatch_data_t data = dispatch_data_create(bytes.data(), bytes.size(), dispatch_get_main_queue(), DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(f.mqtt, data, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t) {});
}

void mqttClose() {
    ++f.mqttGeneration;
    if (f.mqtt) nw_connection_cancel(f.mqtt);
    f.mqtt = nil;
    f.mqttUp = f.mqttSubscribed = false;
    [f.mqttPing invalidate], f.mqttPing = nil;
    [f.mqttRetry invalidate], f.mqttRetry = nil;
}

void mqttLost(const std::string &why) {
    mqttClose();
    f.pskBackfilled = false;  // the query covers what the feed missed
    if (!f.wanted || !config().psk || ADIFOffline()) return;
    int wait = kRetry[std::min<size_t>((size_t)f.mqttFailures, sizeof kRetry / sizeof kRetry[0] - 1)];
    ++f.mqttFailures;
    f.mqttStatus = trf("PSKReporter live feed: {why}; trying again in {n} s.", {{"why", why}, {"n", std::to_string(wait)}});
    changed();
    f.mqttRetry = [NSTimer scheduledTimerWithTimeInterval:wait repeats:NO block:^(NSTimer *) {
        f.mqttRetry = nil;
        mqttStart();
    }];
}

// What the feed is asked for: the reports of the station PSKReporter is asked about, or of the grid square.
std::vector<std::string> mqttTopics(const Config &c) {
    if (pskByArea(c)) {
        f.pskArea = pskAreaOf(c);
        return adif::pskTopicsForSquares(f.pskArea.squares);
    }
    if (c.pskQuery == 1) return adif::pskTopicsForGrid(homeGrid());
    return adif::pskTopicsForCall(pskCall(c));
}

void mqttRead(const std::string &bytes) {
    std::vector<adif::MqttPacket> packets;
    f.mqttIn.feed(bytes, &packets);
    if (f.mqttIn.broken()) return mqttLost(tr("the broker sent something that isn't MQTT"));
    size_t added = 0;
    for (const adif::MqttPacket &p : packets) {
        if (p.type == 2) {  // CONNACK: return code 0 accepts
            if (p.body.size() < 2 || p.body[1] != 0) return mqttLost(tr("the broker refused the connection"));
            f.mqttSubscribed = true;
            f.mqttFailures = 0;
            mqttSend(adif::mqttSubscribe(1, mqttTopics(config())));
            f.mqttUp = true;
            f.mqttStatus = tr("PSKReporter: live from mqtt.pskreporter.info.");
            changed();
        } else if (p.type == 3) {
            std::string topic, payload;
            adif::Spot sp;
            if (adif::mqttPublish(p, &topic, &payload) && adif::parsePskLive(payload, &sp, f.mqttMe) &&
                (f.pskArea.empty() || adif::pskInArea(f.pskArea, sp)))
                f.list.add(std::move(sp)), ++added;
        }
    }
    if (added) {
        f.mqttReports += added;
        f.updated = (long long)time(nullptr);
        f.pskTrouble = false;
        changed();
    }
}

void mqttReceive(nw_connection_t conn, int gen) {
    nw_connection_receive(conn, 1, 65536, ^(dispatch_data_t content, nw_content_context_t, bool complete, nw_error_t error) {
        if (gen != f.mqttGeneration) return;
        if (content) {
            __block std::string bytes;
            dispatch_data_apply(content, ^bool(dispatch_data_t, size_t, const void *buffer, size_t size) {
                bytes.append((const char *)buffer, size);
                return true;
            });
            mqttRead(bytes);
            if (gen != f.mqttGeneration) return;
        }
        if (error || complete)
            return mqttLost(error ? trf("the connection ended (error {n})", {{"n", std::to_string(nw_error_get_error_code(error))}})
                                  : tr("the broker closed the connection"));
        mqttReceive(conn, gen);
    });
}

void mqttStart() {
    mqttClose();
    Config c = config();
    if (!f.wanted || !c.psk || ADIFOffline() || lowPower()) return;
    f.pskArea = adif::PskArea();
    if (mqttTopics(c).empty()) return;  // no callsign, grid or area yet: the query says so
    f.mqttMe = c.pskQuery == 0 ? pskCall(c) : "";
    f.mqttIn = adif::MqttPackets(65536);
    int gen = f.mqttGeneration;
    f.mqttStatus = tr("PSKReporter: connecting to the live feed...");
    nw_endpoint_t endpoint = nw_endpoint_create_host(kMqttHost, std::to_string(kMqttPort).c_str());
    nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DEFAULT_CONFIGURATION, ^(nw_protocol_options_t tcp) {
        nw_tcp_options_set_connection_timeout(tcp, 20);
        nw_tcp_options_set_enable_keepalive(tcp, true);
    });
    nw_connection_t conn = nw_connection_create(endpoint, params);
    f.mqtt = conn;
    nw_connection_set_queue(conn, dispatch_get_main_queue());
    nw_connection_set_state_changed_handler(conn, ^(nw_connection_state_t state, nw_error_t error) {
        if (gen != f.mqttGeneration) return;
        if (state == nw_connection_state_ready) {
            mqttSend(adif::mqttConnect("adiflint-" + std::to_string(arc4random()), 60));
            mqttReceive(conn, gen);
            f.mqttPing = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *) { mqttSend(adif::mqttPing()); }];
        } else if (state == nw_connection_state_failed || state == nw_connection_state_waiting) {
            mqttLost(error ? trf("couldn't connect (error {n})", {{"n", std::to_string(nw_error_get_error_code(error))}}) : tr("couldn't connect"));
        }
    });
    nw_connection_start(conn);
}

// ── Starting and stopping ──

void stopAll() {
    [f.spotholeTimer invalidate], f.spotholeTimer = nil;
    [f.pskTimer invalidate], f.pskTimer = nil;
    [f.clubsotaTimer invalidate], f.clubsotaTimer = nil;
    [f.prune invalidate], f.prune = nil;
    for (const LinkRef &L : f.links) clusterClose(*L);
    f.links.clear();
    mqttClose();
}

void restart() {
    stopAll();
    if (!f.offlineObserver)
        f.offlineObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOfflineChangedNotification
                                                                              object:nil
                                                                               queue:nil
                                                                          usingBlock:^(NSNotification *) { restart(); }];
    if (!f.slowObserver)
        f.slowObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSlowNetworkChangedNotification
                                                                           object:nil
                                                                            queue:nil
                                                                       usingBlock:^(NSNotification *) { restart(); }];
    Config c = config();
    // What Spothole, PSKReporter and ClubsOTA said last still holds (their lists are kept); the nodes start again.
    f.lastStatus.clear();
    if (!c.spothole || f.spotholeStatus == ADIFStd(ADIFOfflineReason())) f.spotholeStatus.clear();
    if (!c.psk) f.pskStatus.clear(), f.mqttStatus.clear();
    if (!c.clubsota) f.clubsotaStatus.clear();
    f.pskBackfilled = false;
    if (!f.wanted) return changed();
    if (ADIFOffline()) {
        f.spotholeStatus = ADIFStd(ADIFOfflineReason());
        return changed();
    }
    if (c.spothole) {
        spotholeFetch();  // unless it was asked in the last 2 minutes
        f.spotholeTimer = [NSTimer scheduledTimerWithTimeInterval:spotholeEvery() repeats:YES block:^(NSTimer *) { spotholeFetch(); }];
    }
    for (const ClusterNode &n : c.clusters) {
        if (!n.on) continue;
        auto L = std::make_shared<Link>();
        L->node = n;
        f.links.push_back(L);
        if (ADIFSlowNetwork()) setLinkStatus(*L, trf("DX cluster: off on a slow connection (Slow Network Connection, {node}).", {{"node", nodeName(*L)}}), false);
        else if (lowPower()) setLinkStatus(*L, trf("DX cluster: off in the Portable style, to save power and data ({node}).", {{"node", nodeName(*L)}}), false);
        else clusterConnect(L);  // Portable: no connection kept open
    }
    if (c.psk && ADIFSlowNetwork()) {
        f.pskStatus = tr("PSKReporter: off on a slow connection (Slow Network Connection, in Preferences).");
    } else if (c.psk) {
        pskFetch();
        if (!lowPower()) mqttStart();
        f.pskTimer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *) { pskFetch(); }];  // asks only every five minutes
    }
    if (c.clubsota) {
        clubsotaFetch();
        f.clubsotaTimer = [NSTimer scheduledTimerWithTimeInterval:lowPower() ? 300 : kClubsotaEvery repeats:YES block:^(NSTimer *) { clubsotaFetch(); }];
    }
    f.prune = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *) {
        size_t before = f.list.spots().size();
        f.list.prune((long long)time(nullptr), kKeep);
        if (f.list.spots().size() != before) changed();
    }];
    changed();
}

// "1" or "0" for a switch; `fallback` while it was never set.
bool flagSetting(const std::string &key, bool fallback) {
    std::string v = setting(key);
    return v.empty() ? fallback : v == "1";
}

// Settings before 1.11 had one node (spotsClusterHost, -Port, -Login, -Commands and the spotsCluster switch): it becomes
// the first of the list, once.
void moveOldNode() {
    if (setting("spotsClustersMoved") == "1") return;
    std::string host = setting("spotsClusterHost");
    if (!host.empty()) {
        setSetting("spotsClusterIds", "c1");
        setSetting("spotsCluster.c1.host", host);
        setSetting("spotsCluster.c1.port", setting("spotsClusterPort"));
        setSetting("spotsCluster.c1.login", setting("spotsClusterLogin"));
        setSetting("spotsCluster.c1.commands", setting("spotsClusterCommands"));
        setSetting("spotsCluster.c1.on", setting("spotsCluster") == "1" ? "1" : "0");
    }
    removeSettings([](std::string_view k) {
        return k == "spotsCluster" || k == "spotsClusterHost" || k == "spotsClusterPort" || k == "spotsClusterLogin" || k == "spotsClusterCommands";
    });
    setSetting("spotsClustersMoved", "1");
}

}  // namespace

// Portable (to save power and data) or a slow connection (Settings → Preferences): no connection kept open, Spothole and
// ClubsOTA asked every five minutes, PSKReporter's reports left out.
bool lowPower() { return setting("mapOperatingStyle") == "portable" || ADIFSlowNetwork(); }

void policyChanged() {
    if (f.wanted) restart();
}

void setWanted(bool w) {
    if (w == f.wanted) return;
    f.wanted = w;
    restart();
}

bool wanted() { return f.wanted; }

void setHomeGrid(const std::string &grid) { f.homeGrid = grid; }

void setFocusCall(const std::string &call) {
    std::string c = upperText(call);
    if (c == f.focusCall) return;
    Config cfg = config();
    std::string was = pskCall(cfg);
    f.focusCall = c;
    if (cfg.pskQuery == 0 && pskCall(cfg) != was) {  // the reports were another station's
        f.list.clear(adif::SpotSource::PskReporter);
        f.pskStatus.clear();
        f.pskBackfilled = false;
        if (f.wanted && config().psk && !ADIFOffline()) {
            pskFetch();
            if (!lowPower()) mqttStart();
        }
        changed();
    }
}

std::string clusterNode() {
    LinkRef L = postingLink();
    return L ? L->node.host + ":" + std::to_string(L->node.port) : "";
}

std::string clusterCall() {
    LinkRef L = postingLink();
    return L ? myCall(L->node.login) : "";
}

void clusterPost(const std::string &command, const std::string &call, void (^done)(bool ok, const std::string &said)) {
    LinkRef L = postingLink();
    if (!L || command.empty()) return done(false, tr("the DX cluster isn't connected"));
    if (L->postDone) L->postDone(false, tr("replaced by a newer spot")), L->postDone = nil;
    [L->postTimer invalidate];
    L->postCall = call;
    L->postDone = done;
    clusterSend(*L, command + "\r\n");
    LinkRef keep = L;
    L->postTimer = [NSTimer scheduledTimerWithTimeInterval:10 repeats:NO block:^(NSTimer *) {
        keep->postTimer = nil;
        if (!keep->postDone) return;
        auto d = keep->postDone;
        keep->postDone = nil;
        d(true, tr(kPostUnconfirmed));
    }];
}

const adif::SpotList &spots() { return f.list; }

void wsjtxDatagram(std::string_view bytes) {
    if (!f.wanted) return;
    std::vector<adif::Spot> heard;
    f.wsjtx.feed(bytes, (long long)time(nullptr), &heard);
    if (heard.empty()) return;
    for (adif::Spot &sp : heard) f.list.add(std::move(sp)), ++f.wsjtxSpots;
    f.wsjtxLast = f.updated = (long long)time(nullptr);
    changed();
}

std::string refreshNow() {
    Config c = config();
    if (!f.wanted) return tr("Tick Show under Spots to fetch them.");
    if (ADIFOffline()) return ADIFStd(ADIFOfflineReason());
    if (!c.spothole && !c.cluster() && !c.psk && !c.clubsota) return tr("No spot source is turned on: choose them in Settings (Spot Sources).");
    std::vector<std::string> said;
    if (c.spothole) {
        double now = CFAbsoluteTimeGetCurrent();
        if (f.spotholeBusy) said.push_back(tr("Spothole: asking now."));
        else if (f.spotholeAsked > 0 && now - f.spotholeAsked < kSpotholeRefresh)
            said.push_back(tr("Spothole: asked less than a minute ago."));
        else {
            f.spotholeAsked = 0;
            spotholeFetch();
            [f.spotholeTimer invalidate];  // the next round 2 minutes from now
            f.spotholeTimer = [NSTimer scheduledTimerWithTimeInterval:spotholeEvery() repeats:YES block:^(NSTimer *) { spotholeFetch(); }];
            said.push_back(tr("Spothole: asking now."));
        }
    }
    for (const LinkRef &L : f.links) {
        if (L->stopped) said.push_back(L->status);  // why it stopped; Settings must change first
        else if (L->retry) {
            [L->retry invalidate], L->retry = nil;
            clusterConnect(L);
            said.push_back(trf("DX cluster: connecting to {node} now.", {{"node", nodeName(*L)}}));
        } else if (L->conn)
            said.push_back(trf("DX cluster: connected to {node}; spots arrive as the node sends them.", {{"node", nodeName(*L)}}));
        else if (!L->status.empty()) said.push_back(L->status);
    }
    if (c.psk) {
        long long now = (long long)time(nullptr), last = std::atoll(setting("spotsPskLast").c_str());
        if (f.pskBusy) said.push_back(tr("PSKReporter: asking now."));
        else if (last > 0 && last <= now && now - last < kPskEvery)
            said.push_back(trf("PSKReporter: asked at most once in 5 minutes; next at {time} UTC.", {{"time", adif::spotTime(last + kPskEvery)}}));
        else {
            pskFetch();
            said.push_back(f.pskBusy ? tr("PSKReporter: asking now.") : f.pskStatus);
        }
    }
    if (c.clubsota) {
        clubsotaFetch();
        said.push_back(tr("ClubsOTA: asking now."));
    }
    {
        size_t before = f.list.spots().size();
        f.list.prune((long long)time(nullptr), kKeep);
        if (f.list.spots().size() != before) changed();
    }
    std::string out;
    for (const std::string &s : said)
        if (!s.empty()) out += (out.empty() ? "" : " ") + s;
    return out;
}

long long lastUpdate() { return f.updated; }

std::vector<std::string> troubled() {
    std::vector<std::string> out;
    if (!f.wanted) return out;
    Config c = config();
    if (ADIFOffline()) {
        if (c.spothole || c.cluster() || c.psk || c.clubsota) out.push_back(tr("Offline Mode"));
        return out;
    }
    if (c.spothole && f.spotholeTrouble) out.push_back("Spothole");
    if (std::any_of(f.links.begin(), f.links.end(), [](const LinkRef &L) { return L->trouble; })) out.push_back(tr("DX cluster"));
    if (c.psk && f.pskTrouble) out.push_back("PSKReporter");
    if (c.clubsota && f.clubsotaTrouble) out.push_back("ClubsOTA");
    return out;
}

std::string status() {
    std::string out;
    std::string live = f.mqttUp ? trp("PSKReporter live: {n} report received so far.", "PSKReporter live: {n} reports received so far.",
                                     (long long)f.mqttReports, {})
                                : f.mqttStatus;
    std::string local = f.wsjtxLast ? trp("WSJT-X: {n} station heard on this Mac.", "WSJT-X: {n} stations heard on this Mac.", (long long)f.wsjtxSpots, {}) : "";
    std::vector<const std::string *> lines = {&f.spotholeStatus};
    for (const LinkRef &L : f.links) lines.push_back(&L->status);
    for (const std::string *s : {&f.pskStatus, &live, &f.clubsotaStatus, &local}) lines.push_back(s);
    for (const std::string *s : lines)
        if (!s->empty()) out += (out.empty() ? "" : "\n") + *s;
    return out;
}

std::string clusterStatus(const std::string &id) {
    for (const LinkRef &L : f.links)
        if (L->node.id == id) return L->status;
    auto it = f.lastStatus.find(id);
    return it == f.lastStatus.end() ? "" : it->second;
}

std::string clubsotaStatus() { return f.clubsotaStatus; }

int sourceState(const std::string &key) {
    if (!f.wanted || ADIFOffline()) return 0;
    Config c = config();
    if (key == "spothole") return !c.spothole ? 0 : f.spotholeTrouble ? 3 : f.spotholeBusy && f.spotholeStatus.empty() ? 1 : !f.spotholeStatus.empty() ? 2 : 1;
    if (key == "psk") return !c.psk ? 0 : f.pskTrouble ? 3 : f.mqttUp || !f.pskStatus.empty() ? 2 : 1;
    if (key == "clubsota") return !c.clubsota ? 0 : f.clubsotaTrouble ? 3 : !f.clubsotaStatus.empty() ? 2 : 1;
    if (key.rfind("node.", 0) == 0)
        for (const LinkRef &L : f.links)
            if (L->node.id == key.substr(5)) return L->stopped || L->trouble ? 3 : L->conn && L->loginSent ? 2 : 1;
    return 0;
}

std::string sourceStatus(const std::string &key) {
    if (key == "spothole") return f.spotholeStatus;
    if (key == "psk") {
        std::string live = f.mqttUp ? trp("PSKReporter live: {n} report received so far.", "PSKReporter live: {n} reports received so far.",
                                         (long long)f.mqttReports, {})
                                    : f.mqttStatus;
        return f.pskStatus + (f.pskStatus.empty() || live.empty() ? "" : "\n") + live;
    }
    if (key == "clubsota") return f.clubsotaStatus;
    if (key.rfind("node.", 0) == 0) return clusterStatus(key.substr(5));
    return "";
}

namespace {
double accountsAsked = 0;  // when config() last asked whether ClubsOTA's and HRDLog.net's accounts are set up
bool clubsotaAccount = false, hrdlogAccount = false;
}  // namespace

void accountsChanged() { accountsAsked = 0; }

Config config() {
    moveOldNode();
    Config c;
    c.spothole = flagSetting("spotsSpothole", true);
    c.spotholePrograms = flagSetting("spotsSpotholePrograms", true);
    c.spotholeDx = flagSetting("spotsSpotholeDx", true);
    std::string ids = setting("spotsClusterIds");
    for (size_t b = 0; b < ids.size();) {
        size_t e = ids.find(',', b);
        if (e == std::string::npos) e = ids.size();
        std::string id = ids.substr(b, e - b);
        b = e + 1;
        if (id.empty()) continue;
        ClusterNode n;
        n.id = id;
        std::string k = "spotsCluster." + id + ".";
        n.name = setting(k + "name");
        n.host = setting(k + "host");
        n.port = std::atoi(setting(k + "port").c_str());
        n.login = setting(k + "login");
        n.commands = setting(k + "commands");
        n.on = flagSetting(k + "on", true);
        n.noSkimmer = flagSetting(k + "noSkimmer", false);
        n.post = flagSetting(k + "post", true);
        c.clusters.push_back(std::move(n));
    }
    c.psk = flagSetting("spotsPsk", true);
    c.pskQuery = std::clamp(std::atoi(setting("spotsPskQuery").c_str()), 0, 3);
    c.pskCall = setting("spotsPskCall");
    c.pskArea = setting("spotsPskArea");
    c.email = setting("spotsPskEmail");
    // Whether ClubsOTA's and HRDLog.net's accounts are set up: asked of the Keychain at most every 2 seconds, since New QSO
    // asks for the configuration as you type.
    double now = CFAbsoluteTimeGetCurrent();
    if (now - accountsAsked > 2 || now < accountsAsked) {
        accountsAsked = now;
        clubsotaAccount = ADIFIntegrationAccount("clubsota") != nil;
        hrdlogAccount = ADIFHasSecret(ADIFSourceHRDLog);
    }
    c.clubsotaAdded = setting("spotsClubsotaAdded") == "1";
    c.clubsotaShown = c.clubsotaAdded || clubsotaAccount;
    c.clubsota = c.clubsotaShown && flagSetting("spotsClubsota", true);
    c.clubsotaBoard = setting("spotsClubsotaBoard") == "1";
    c.hrdlogShown = hrdlogAccount;
    c.hrdlog = c.hrdlogShown && flagSetting("spotsHrdlog", true);
    return c;
}

std::string newClusterId(const Config &c) {
    for (int k = 1;; ++k) {
        std::string id = "c" + std::to_string(k);
        if (std::none_of(c.clusters.begin(), c.clusters.end(), [&](const ClusterNode &n) { return n.id == id; })) return id;
    }
}

void setConfig(const Config &c) {
    Config was = config();
    setSetting("spotsSpothole", c.spothole ? "1" : "0");
    setSetting("spotsSpotholePrograms", c.spotholePrograms ? "1" : "0");
    setSetting("spotsSpotholeDx", c.spotholeDx ? "1" : "0");
    std::string ids;
    for (const ClusterNode &n : c.clusters) {
        ids += (ids.empty() ? "" : ",") + n.id;
        std::string k = "spotsCluster." + n.id + ".";
        setSetting(k + "name", n.name);
        setSetting(k + "host", n.host);
        setSetting(k + "port", n.port > 0 ? std::to_string(n.port) : "");
        setSetting(k + "login", n.login);
        setSetting(k + "commands", n.commands);
        setSetting(k + "on", n.on ? "1" : "0");
        setSetting(k + "noSkimmer", n.noSkimmer ? "1" : "0");
        setSetting(k + "post", n.post ? "1" : "0");
    }
    setSetting("spotsClusterIds", ids);
    for (const ClusterNode &n : was.clusters)  // a node removed: its settings go too
        if (std::none_of(c.clusters.begin(), c.clusters.end(), [&](const ClusterNode &m) { return m.id == n.id; })) {
            std::string prefix = "spotsCluster." + n.id + ".";
            removeSettings([&](std::string_view k) { return k.substr(0, prefix.size()) == prefix; });
            f.lastStatus.erase(n.id);
        }
    setSetting("spotsPsk", c.psk ? "1" : "0");
    setSetting("spotsPskQuery", std::to_string(c.pskQuery));
    setSetting("spotsPskCall", c.pskCall);
    setSetting("spotsPskArea", c.pskArea);
    setSetting("spotsPskEmail", c.email);
    setSetting("spotsClubsotaAdded", c.clubsotaAdded ? "1" : "0");
    setSetting("spotsClubsota", c.clubsota ? "1" : "0");
    setSetting("spotsClubsotaBoard", c.clubsotaBoard ? "1" : "0");
    setSetting("spotsHrdlog", c.hrdlog ? "1" : "0");
    if (c.spothole && !was.spothole) f.spotholeAsked = 0;  // turned on: ask at once
    if (c.spotholePrograms != was.spotholePrograms || c.spotholeDx != was.spotholeDx)  // other spots asked for: from the start
        f.list.clear(adif::SpotSource::Spothole), f.receivedSince = 0, f.spotholeAsked = 0;
    if (c.pskQuery != was.pskQuery || c.pskCall != was.pskCall || c.pskArea != was.pskArea) f.pskStatus.clear();
    // A feed turned off takes its spots with it.
    if (!c.spothole && was.spothole) f.list.clear(adif::SpotSource::Spothole), f.receivedSince = 0;
    // A node added, removed or changed (not only moved, nor its "may post" box): its connection starts again.
    bool nodesChanged = c.clusters.size() != was.clusters.size();
    for (const ClusterNode &a : c.clusters) {
        auto b = std::find_if(was.clusters.begin(), was.clusters.end(), [&](const ClusterNode &w) { return w.id == a.id; });
        nodesChanged = nodesChanged || b == was.clusters.end() || a.host != b->host || a.port != b->port || a.login != b->login ||
                       a.on != b->on || a.noSkimmer != b->noSkimmer || a.commands != b->commands;
    }
    if (nodesChanged) f.list.clear(adif::SpotSource::Cluster);
    bool feedsChanged = nodesChanged || c.spothole != was.spothole || c.spotholePrograms != was.spotholePrograms || c.spotholeDx != was.spotholeDx ||
                        c.psk != was.psk || c.pskQuery != was.pskQuery || c.pskCall != was.pskCall || c.pskArea != was.pskArea ||
                        c.email != was.email || c.clubsota != was.clubsota || c.clubsotaBoard != was.clubsotaBoard;
    if ((!c.psk && was.psk) || c.pskQuery != was.pskQuery || c.pskCall != was.pskCall || c.pskArea != was.pskArea) f.list.clear(adif::SpotSource::PskReporter);
    if (!c.clubsota || c.clubsotaBoard != was.clubsotaBoard) f.list.clear(adif::SpotSource::ClubsOTA);
    if (f.wanted && feedsChanged) restart();  // the order, or a "may post" box, needs no new connections
    else changed();
}

}  // namespace spotfeeds
