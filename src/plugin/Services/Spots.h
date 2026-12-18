// The spot feeds behind the Map's Spots layer: Spothole, DX cluster nodes (telnet, your callsign as
// the login; any number, each its own connection), PSKReporter (who hears your callsign) and
// ClubsOTA's spots. Each runs only while the layer shows and only if it is turned on in Settings →
// Spot Sources; none runs in offline mode. Their spots go into one list;
// ADIFSpotsChangedNotification says it changed.
// AppKit, Foundation and Network.framework.
//
// Threading: the main queue, all of it: the connections' handlers (nw_connection_set_queue), the requests' completions and the
//            timers run there, so the feeds' state is the main thread's, asserted in a build without NDEBUG.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_spots.h"

#include <string>
#include <string_view>
#include <vector>

extern NSString *const ADIFSpotsChangedNotification;

// A Spothole spot (GET /api/v3/spots): dx_call, freq (Hz), mode, time (Unix seconds) or time_iso,
// activities (the first is the program), activity_refs (id, name, grid), dx_grid, dx_latitude and
// dx_longitude with dx_location_good, de_call, de_grid, de_latitude and de_longitude, comment,
// source, id. Empty activator when it isn't usable. Spothole's received_time goes to `received`.
adif::Spot ADIFSpotholeSpot(NSDictionary *d, long long *received = nullptr);

namespace spotfeeds {

// The Map's Spots layer turned on or off (or the Map closed): the feeds turned on in Settings
// start or stop.
void setWanted(bool wanted);
// The Map's home grid (Settings, else the log's most used MY_GRIDSQUARE), for PSKReporter's
// Around my grid square when Settings has no grid.
void setHomeGrid(const std::string &grid);
// The Map's "Only spots of" callsign ("" none): PSKReporter asks about it while it is set (Of my
// callsign), in place of Settings' callsign, so the Map shows who heard that station. PSKReporter's
// live feed (MQTT, mqtt.pskreporter.info) streams its reports as they are made; the 5-minute
// query only fills in what came before.
void setFocusCall(const std::string &call);

// A datagram from WSJT-X's UDP server (Sync Activity's listener): its decodes become spots (source
// WSJT-X) heard by your own station, with who they are working in the comment, while the Spots
// layer shows.
void wsjtxDatagram(std::string_view bytes);

// Posting a spot on the DX cluster (after New QSO logs a QSO, when you say Send): on the first node
// in Settings' order that is logged in. Its node and callsign, else "".
std::string clusterNode();
std::string clusterCall();
// Sends `command` (adif::clusterSpotCommand's) on the connection; `done` gets whether the node took
// it and what it said: its echo of the spot, a refusal ("Sorry..."), or nothing within 10 s (sent,
// unconfirmed: ok). Fails at once when the cluster isn't connected.
void clusterPost(const std::string &command, const std::string &call, void (^done)(bool ok, const std::string &said));
bool wanted();
// Every spot the feeds have now, newest first.
const adif::SpotList &spots();
// What each feed is doing, one line each, for the Map ("DX cluster: connected to ...").
std::string status();
// The sources turned on whose last request failed (or the cluster that is down, or Offline Mode),
// by name: the Map's live dot is orange while any is, however fresh the others' spots are.
std::vector<std::string> troubled();
// When a feed last brought spots (Unix seconds; 0 none yet): Spothole or PSKReporter answering,
// or the DX cluster sending one.
long long lastUpdate();
// The Map's Refresh: each feed turned on asks again now, within its limits. Spothole is asked
// unless it was asked in the last minute (and its 2-minute round starts again); PSKReporter only
// when 5 minutes have passed since it was last asked, as it asks; a DX cluster waiting to
// reconnect connects now (a connected one sends its spots as they come). Says what each did.
std::string refreshNow();

// The Portable operating style's lighter use of the network: Spothole every 5 minutes instead of
// 2, and no connection kept open (the DX cluster, PSKReporter's live feed); PSKReporter's query
// asks every 5 minutes as always. policyChanged: the style changed, the feeds start again as it says.
bool lowPower();
void policyChanged();

// A DX cluster node in Settings → Spot Sources: any number, each connecting while it is on.
struct ClusterNode {
    std::string id;        // "c1": its settings' keys, kept while it exists
    std::string name;      // what Settings calls it; "" its host and port
    std::string host;
    int port = 0;
    std::string login;     // "" is Your Station's callsign
    std::string commands;  // sent after logging in, ";" between (the node's own: its software's help)
    bool on = true;
    bool noSkimmer = false;  // leave out its skimmer spots (a spotter ending "-#", as the RBN's are)
    bool post = true;        // New QSO may post your spots to it (some nodes take them only with a password or registration)
    std::string label() const;  // its name, else host:port
};

// Settings → Spot Sources, saved in ADIFLint.ini. Spothole and PSKReporter are always there (on at
// first; switched off, not removed); the nodes are added and removed; ClubsOTA shows when its
// account is set up (or it is added), HRDLog.net when its account is.
struct Config {
    bool spothole = true;
    bool spotholePrograms = true;  // Spothole: the programs' spots (POTA, WWFF, GMA...)
    bool spotholeDx = true;        // Spothole: plain DX spots (the clusters and the RBN it reads)
    std::vector<ClusterNode> clusters;  // in Settings' order (the cards' order, dragged)
    bool cluster() const;          // a node is on
    // The node New QSO's Spot when logging posts to: the first in the order that is on and takes your spots; -1 none.
    int postingNode() const;
    // The old single node's fields, read only to move it into `clusters` (Settings before 1.11).
    std::string host, login, commands;
    int port = 0;
    bool psk = true;
    // PSKReporter: 0 a callsign on either side (who heard it, what it heard), 1 around your grid square,
    // 2 an ARRL section's region (its division), 3 a state; either station in it.
    int pskQuery = 0;
    std::string pskCall;  // PSKReporter's callsign: "" is Your Station's
    std::string pskArea;  // the section (2) or state (3): "" is where Your Station's grid is
    std::string email;  // PSKReporter's appcontact, when given
    // ClubsOTA (https://clubsota.app/api/docs): its spots on the Map (public, every minute), and Myself, on ClubsOTA in
    // New QSO's Spot when logging (its account's). Shown in Settings when its account is set up or it was added.
    bool clubsotaShown = false;    // worked out: an account, or added
    bool clubsotaAdded = false;    // added in Spot Sources (no account needed to read its spots)
    bool clubsota = true;          // its switch
    bool clubsotaBoard = false;    // its whole board (with POTA's, which Spothole also has), not only its own and the RBN's
    // HRDLog.net On Air (its account's): My frequency, on HRDLog.net On Air offered in Spot when logging.
    bool hrdlogShown = false;      // worked out: its account is set up
    bool hrdlog = true;            // its switch
};
Config config();
void setConfig(const Config &c);  // saved, then the feeds restart as needed
// A new node's id ("c1", "c2"...): one no node has.
std::string newClusterId(const Config &c);
// What a node, or ClubsOTA's spots, is doing now (Settings' card); "" before it starts.
std::string clusterStatus(const std::string &id);
std::string clubsotaStatus();
// A source's state for its card, by Settings' key (spothole, psk, node.<id>, clubsota): 0 waiting (the Map isn't
// showing spots, or it is off), 1 starting or asking, 2 working (connected, or its last answer came), 3 in trouble.
// And its last line of status ("" none yet).
int sourceState(const std::string &key);
std::string sourceStatus(const std::string &key);
// What clusterPost's done says when the node didn't echo the spot within 10 seconds: sent, not confirmed.
extern const char *const kPostUnconfirmed;
// An account was added, removed or switched: whether ClubsOTA's and HRDLog.net's are set up is asked again (config() keeps
// the answer for 2 seconds, as New QSO asks for the configuration as you type).
void accountsChanged();

// The cluster nodes Settings suggests: node call, host, port, software and a note, as the lists name them (NG3K's,
// updated 31 July 2026; DXCluster.info's, 7 November 2026; the nodes' own pages), all logging in with a callsign.
// Every list says a node can be down: none is checked here.
struct Node {
    const char *call;
    const char *host;
    int port;
    const char *software;
    const char *note;
    bool takesSpots;  // its page or list says a callsign login may post spots (false: a password, registration, or a skimmer feed)
};
extern const Node kNodes[];
extern const size_t kNodeCount;
// Commands a node's software documents for choosing its spots, to send after logging in: software, command, what it
// does, and where it is documented.
struct NodeCommand {
    const char *software;
    const char *command;
    const char *what;
};
extern const NodeCommand kNodeCommands[];
extern const size_t kNodeCommandCount;

}  // namespace spotfeeds
