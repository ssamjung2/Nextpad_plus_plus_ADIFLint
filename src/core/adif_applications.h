// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The programs on this Mac (or the network) that ADIF Lint hears, for Settings → Applications, in two layers as the online
// integrations have (adif_integrations.h): the catalog, each program ADIF Lint can hear (what it sends, how, on which port by
// default, and how to set it up, in its own documentation's words where they were read); and the instances, the user's (which
// programs are added, in what order, on or off, and their port, multicast group, file or address). It only describes:
// Services/Capture.mm and Services/Radio.mm listen and ask. Instances on the same protocol and port share one listener: a
// datagram is told apart by what it says (a WSJT-X message by its sender's Id), never by its port alone.
//
// Settings:  applications (the instances' ids) and application.<id>.<key> (stored keys: never renamed).
// See:       docs/design/ADIF-Lint-macOS-application-integrations.md, section 6, "Port collision and protocol discrimination".
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::apps {

/// How a program sends to ADIF Lint, or how ADIF Lint asks it.
enum class Protocol {
    WsjtxUdp,      ///< WSJT-X's UDP messages (WSJT-X, JTDX, JS8Call), and JS8Call's JSON on the same port
    AdifUdp,       ///< ADIF records over UDP (WSJT-X's secondary server, Log4OM, fldigi, HRD's QSO forwarding)
    N1mmUdp,       ///< N1MM Logger+'s XML broadcasts (contacts, RadioInfo)
    MacLoggerUdp,  ///< MacLoggerDX's UDP Broadcast reports
    LoggerTcp,     ///< logger commands over TCP (DXKeeper's, HRD's), as GridTracker sends them
    Rigctld,       ///< Hamlib's rigctld, asked for the radio's frequency, mode and PTT
    FileWatch,     ///< an ADIF file another program appends to
};
/// A protocol's name as the card's subtitle says it: "UDP", "TCP", "rigctld", "file".
const char *protocolName(Protocol p);
/// Whether a protocol has a port to listen on (or rigctld's to ask): all but a watched file.
bool usesPort(Protocol p);

/// What a program gives ADIF Lint: its pills on the card.
enum Gives : uint32_t {
    kQsos = 1u << 0,     ///< the QSOs it logs
    kRadio = 1u << 1,    ///< its radio's frequency and mode
    kDecodes = 1u << 2,  ///< what it decodes, as spots heard by your station (the Map's Spots layer)
    kSpots = 1u << 3,    ///< spots it reports
};

/// A program of the catalog.
struct App {
    const char *id;        ///< "wsjtx": kept in the settings (never renamed)
    const char *name;      ///< "WSJT-X"
    const char *group;     ///< digital, logger, radio, file: Add Application's groups
    Protocol protocol;     ///< how it sends
    int port;              ///< its default port; 0 none
    uint32_t gives;        ///< what it gives (Gives)
    const char *client;    ///< a WSJT-X-protocol program's sender Id begins with this ("WSJT-X", "JTDX", "JS8Call"); "" any
    const char *summary;   ///< a line on what it sends
    const char *setup;     ///< how to set the program up to send to ADIF Lint
    const char *symbol;    ///< its SF Symbol
};
/// The catalog, in Add Application's order.
const std::vector<App> &catalog();
/// The catalog's program with `id`, or null.
const App *find(std::string_view id);
/// A group's title: "Digital modes", "Loggers", "Radio control", "Files"; "Other" for any other group.
const char *groupTitle(std::string_view group);

/// A program the user added, with its settings.
struct Instance {
    std::string id;         ///< "a1": its settings' keys
    std::string app;        ///< the catalog's id
    bool on = true;         ///< switched on
    int port = 0;           ///< 0: the program's default
    std::string multicast;  ///< WSJT-X's UDP: a multicast group to join (224.0.0.0 to 239.255.255.255), "" none
    std::string path;       ///< a watched file
    std::string address;    ///< rigctld: host:port
    bool radio = false;     ///< N1MM Logger+, MacLoggerDX: New QSO follows the radio it reports
};

/// Reads a setting by its key (as the registry's text access does).
using Get = std::function<std::string(const std::string &key)>;
/// Writes a setting by its key.
using Set = std::function<void(const std::string &key, const std::string &value)>;

/// The instances, in order. When "applications" was never written, the settings of earlier versions (Sync Activity's, when it
/// was Monitor, and Radio's) become instances once: each source it listened to (by its switch, or its default), each watched
/// file, and rigctld when it was the radio; none for someone who never set it up. `wsjtxLog` is WSJT-X's own log, so a watched
/// copy of it becomes WSJT-X's log rather than any file. A program this version doesn't know is left out.
std::vector<Instance> load(const Get &get, const std::string &wsjtxLog);
/// Writes the instances, and marks the settings of earlier versions as moved, so an empty list stays empty.
void save(const std::vector<Instance> &instances, const Set &set);
/// An id no instance has: "a1", "a2"...
std::string newId(const std::vector<Instance> &instances);
/// A new instance of `app`, switched on, with the program's defaults and an id none of `existing` has.
Instance make(const App &app, const std::vector<Instance> &existing);

/// The port an instance uses: its own, else its program's (`testBase`: the tests' ports, base + the protocol's place among
/// WSJT-X, ADIF, N1MM, TCP and MacLoggerDX; 0 none). Rigctld's is its address's; a watched file has none (0).
int portOf(const Instance &i, int testBase = 0);
/// A problem with an instance's settings, or "": a program this version doesn't know, no file chosen, a multicast group that
/// isn't one, a rigctld address without a port.
std::string problem(const Instance &i);

/// What Sync Activity opens: one listener for each protocol and port the instances that are on need, with the instances it
/// serves (a WSJT-X listener joins the first multicast group they name). Rigctld and watched files have none.
struct Listener {
    Protocol protocol = Protocol::WsjtxUdp;  ///< what it hears
    int port = 0;                            ///< where
    std::string multicast;                   ///< the multicast group a WSJT-X listener joins; "" none
    std::vector<std::string> instances;  ///< ids, in the instances' order
};
/// The listeners the instances need: each instance on, with no problem, on its protocol and port.
std::vector<Listener> listeners(const std::vector<Instance> &instances, int testBase = 0);
/// The instance a message on `l` belongs to: on a WSJT-X listener, the one whose program's Id the sender's begins with
/// ("WSJT-X - IC7300" is WSJT-X's; pass "JS8Call" for JS8Call's JSON, which has no Id), switched on or off, so that one
/// switched off has its messages dropped. A sender none names, and every message on the other listeners, goes to the first
/// instance there that is on, or when none is, to the first (off, so the message is dropped). nullptr when no instance is on
/// the listener's protocol and port.
const Instance *owner(const std::vector<Instance> &instances, const Listener &l, std::string_view clientId, int testBase = 0);

/// A WSJT-X message's sender Id (its header's utf8 Id, NetworkMessage.hpp), "" when it isn't one.
std::string wsjtxClientId(std::string_view bytes);

}  // namespace adif::apps
