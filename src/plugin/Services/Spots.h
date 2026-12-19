// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The spot feeds behind the Map's Spots layer: Spothole, DX cluster nodes (any number, each its own connection), PSKReporter
// and ClubsOTA, with WSJT-X's decodes on this Mac, in one list. Each runs only while the layer shows and only if it is turned
// on in Settings → Spot Sources; none runs in offline mode.
//
// Settings:      Spot Sources' spots… keys, each node's spotsCluster.<id>.… keys, and spotsPskLast (adif_settings.h).
// Notifications: ADIFSpotsChangedNotification, half a second after a change (once for the changes made meanwhile).
// Network:       HTTPS through Lookup.h (Foundation/Network.h's sessions): Spothole's and ClubsOTA's spots, PSKReporter's
//                reports. Telnet over TCP to each node on: your callsign, its commands, the spots you post. PSKReporter's
//                MQTT feed over TLS (mqtt.pskreporter.info), subscribed to your callsign, grid square or area.
// Threading:     the main queue for all of it (connection handlers, completions, timers), asserted in a build without NDEBUG.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_spots.h"

#include <string>
#include <string_view>
#include <vector>

/// Posted on the main queue half a second after the spots or a feed's status change, once for the changes made meanwhile.
extern NSString *const ADIFSpotsChangedNotification;

namespace spotfeeds {

/// The Map's Spots layer turned on or off (or the Map closed): the feeds turned on in Settings start or stop.
void setWanted(bool wanted);
/// The Map's home grid (Settings, else the log's most used MY_GRIDSQUARE), for PSKReporter's Around my grid square when
/// Settings has no grid.
void setHomeGrid(const std::string &grid);
/// The Map's "Only spots of" callsign ("" none): PSKReporter asks about it while it is set (Of my callsign), in place of
/// Settings' callsign, so the Map shows who heard that station. PSKReporter's live feed (MQTT, mqtt.pskreporter.info) streams
/// its reports as they are made; the 5-minute query only fills in what came before.
void setFocusCall(const std::string &call);

/// A datagram from WSJT-X's UDP server (Capture's listener): its decodes become spots (source WSJT-X) heard by your own
/// station, with who they are working in the comment, while the Spots layer shows.
void wsjtxDatagram(std::string_view bytes);

/// The node a spot is posted on (after New QSO logs a QSO, when you say Send): the first in Settings' order that is on and
/// takes your spots, while it is logged in. Its host and port, else "".
std::string clusterNode();
/// The callsign that node is logged in with, else "".
std::string clusterCall();
/// Sends `command` (adif::clusterSpotCommand's) on that node's connection; `done` gets whether the node took it and what it
/// said: its echo of the spot, a refusal ("Sorry..."), or nothing within 10 s (sent, unconfirmed: ok). Fails at once when the
/// node isn't connected; a post still waiting is told false when a newer one replaces it.
void clusterPost(const std::string &command, const std::string &call, void (^done)(bool ok, const std::string &said));
/// Whether the Map's Spots layer wants the feeds (setWanted).
bool wanted();
/// Every spot the feeds have now, newest first (at most 5,000, none older than a day). Main thread.
const adif::SpotList &spots();
/// What each feed is doing, one line each, for the Map ("DX cluster: connected to ...").
std::string status();
/// The sources turned on whose last request failed (or the cluster that is down, or Offline Mode), by name: the Map's live dot
/// is orange while any is, however fresh the others' spots are.
std::vector<std::string> troubled();
/// When a feed last brought spots (Unix seconds; 0 none yet).
long long lastUpdate();
/// The Map's Refresh: each feed turned on asks again now, within its limits. Spothole is asked unless it was asked in the last
/// minute (and its round of asking starts again); PSKReporter only when 5 minutes have passed since it was last asked, as it
/// asks; ClubsOTA at once; a DX cluster waiting to reconnect connects now (a connected one sends its spots as they come).
/// Says what each did.
std::string refreshNow();

/// The operating style changed: the feeds start again as it says. The Portable style (like Slow Network Connection) uses the
/// network lightly: Spothole and ClubsOTA every 5 minutes, and no connection kept open (the DX cluster, PSKReporter's live
/// feed); PSKReporter's query asks every 5 minutes as always.
void policyChanged();

/// A DX cluster node in Settings → Spot Sources: any number, each connecting while it is on.
struct ClusterNode {
    std::string id;        ///< "c1": its settings' keys (spotsCluster.c1.…), kept while it exists
    std::string name;      ///< what Settings calls it; "" its host and port
    std::string host;      ///< the node's host name
    int port = 0;          ///< its telnet port
    std::string login;     ///< "" is Your Station's callsign
    std::string commands;  ///< sent after logging in, ";" between (the node's own: its software's help)
    bool on = true;        ///< it connects while the feeds run
    bool noSkimmer = false;  ///< leave out its skimmer spots (a spotter ending "-#", as the RBN's are)
    bool post = true;        ///< New QSO may post your spots to it (some nodes take them only with a password or registration)
    /// Its name, else host:port.
    std::string label() const;
};

/// Settings → Spot Sources, saved in ADIFLint.ini. Spothole and PSKReporter are always there (on at first; switched off, not
/// removed); the nodes are added and removed; ClubsOTA shows when its account is set up (or it is added), HRDLog.net when its
/// account is.
struct Config {
    bool spothole = true;               ///< Spothole's switch
    bool spotholePrograms = true;       ///< Spothole: the programs' spots (POTA, WWFF, GMA...)
    bool spotholeDx = true;             ///< Spothole: plain DX spots (the clusters and the RBN it reads)
    std::vector<ClusterNode> clusters;  ///< in Settings' order (the cards' order, dragged)
    /// Whether a node is on.
    bool cluster() const;
    /// The node New QSO's Spot when logging posts to: the first in the order that is on and takes your spots; -1 none.
    int postingNode() const;
    /// Not set or read: the single node that 1.10 and earlier kept is moved into `clusters` from its settings, once, by config().
    std::string host, login, commands;
    /// Not set or read, as `host`.
    int port = 0;
    bool psk = true;  ///< PSKReporter's switch
    /// PSKReporter: 0 a callsign on either side (who heard it, what it heard), 1 around your grid square, 2 an ARRL section's
    /// region (its division), 3 a state; either station in it.
    int pskQuery = 0;
    std::string pskCall;  ///< PSKReporter's callsign: "" is Your Station's
    std::string pskArea;  ///< the section (2) or state (3): "" is where Your Station's grid is
    std::string email;    ///< PSKReporter's appcontact, when given
    // ClubsOTA (https://clubsota.app/api/docs): its spots on the Map (public, every minute), and Myself, on ClubsOTA in
    // New QSO's Spot when logging (its account's). Shown in Settings when its account is set up or it was added.
    bool clubsotaShown = false;  ///< ClubsOTA shown in Settings, worked out: an account, or added
    bool clubsotaAdded = false;  ///< ClubsOTA added in Spot Sources (no account needed to read its spots)
    bool clubsota = true;        ///< ClubsOTA's switch (false while it isn't shown)
    bool clubsotaBoard = false;  ///< ClubsOTA's whole board (with POTA's, which Spothole also has), not only its own and the RBN's
    // HRDLog.net On Air (its account's): My frequency, on HRDLog.net On Air offered in Spot when logging.
    bool hrdlogShown = false;  ///< HRDLog.net shown, worked out: its account is set up
    bool hrdlog = true;        ///< HRDLog.net's switch (false while it isn't shown)
};
/// Spot Sources as the settings keep them (the single node of 1.10 and earlier moved into the list first, once). Whether
/// ClubsOTA's and HRDLog.net's accounts are set up is asked of the Keychain at most every 2 seconds.
Config config();
/// Saves Spot Sources; a removed node's settings go, and a feed turned off, or asked for other spots, loses its spots. The
/// feeds start again when a source or a node's connection changed (not for the order or a "may post" box).
void setConfig(const Config &c);
/// A new node's id ("c1", "c2"...): one no node has.
std::string newClusterId(const Config &c);
/// A source's state for its card, by Settings' key (spothole, psk, node.<id>, clubsota): 0 waiting (the Map isn't showing
/// spots, or it is off), 1 starting or asking, 2 working (connected, or its last answer came), 3 in trouble.
int sourceState(const std::string &key);
/// A source's last line of status, by the same key ("" none yet).
std::string sourceStatus(const std::string &key);
/// What clusterPost's done says when the node didn't echo the spot within 10 seconds: sent, not confirmed (an English key, for
/// tr).
extern const char *const kPostUnconfirmed;
/// An account was added, removed or switched: whether ClubsOTA's and HRDLog.net's are set up is asked again (config() keeps
/// the answer for 2 seconds, as New QSO asks for the configuration as you type).
void accountsChanged();

/// A cluster node Settings suggests, as the lists name it (NG3K's, updated 31 July 2026; DXCluster.info's, 7 November 2026;
/// the nodes' own pages), all logging in with a callsign. Every list says a node can be down: none is checked here.
struct Node {
    const char *call;      ///< the node's callsign
    const char *host;      ///< its host name
    int port;              ///< its telnet port
    const char *software;  ///< DXSpider, AR-Cluster or CC Cluster
    const char *note;      ///< where it is and what it offers (an English key, for tr)
    bool takesSpots;  ///< its page or list says a callsign login may post spots (false: a password, registration, or a skimmer feed)
};
/// The nodes Settings suggests, in its order.
extern const Node kNodes[];
/// How many kNodes there are.
extern const size_t kNodeCount;
/// A command a node's software documents for choosing its spots, to send after logging in (the sources beside the table, in
/// Spots.mm).
struct NodeCommand {
    const char *software;  ///< the node software it is for
    const char *command;   ///< the command, as typed
    const char *what;      ///< what it does (an English key, for tr)
};
/// The commands Settings offers, by software.
extern const NodeCommand kNodeCommands[];
/// How many kNodeCommands there are.
extern const size_t kNodeCommandCount;

}  // namespace spotfeeds
