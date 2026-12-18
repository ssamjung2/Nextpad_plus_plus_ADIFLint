// The programs on this Mac (or the network) that ADIF Lint hears: Settings → Applications. Two layers, as the online
// integrations have (adif_integrations.h):
//
//   the catalog    each program ADIF Lint can hear: what it sends, how, on which port by default, and how to set it up,
//                  in that program's own documentation's words where they were read (adif_capture.h, adif_apps.h);
//   the instances  the user's: which programs are added, in what order, switched on or off, and their port, multicast
//                  group, file or address. Kept in ADIFLint.ini ("applications" lists them; "application.<id>.<key>").
//
// It only describes; Capture.mm and Radio.mm listen and ask. Instances on the same protocol and port share one listener:
// a datagram is told apart by what it says (a WSJT-X message by its sender's Id), never by its port alone
// (docs/ADIF-Lint-macOS-application-integrations.md, section 6). Plain C++17.
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::apps {

enum class Protocol {
    WsjtxUdp,      // WSJT-X's UDP messages (WSJT-X, JTDX, JS8Call), and JS8Call's JSON on the same port
    AdifUdp,       // ADIF records over UDP (WSJT-X's secondary server, Log4OM, fldigi, HRD's QSO forwarding)
    N1mmUdp,       // N1MM Logger+'s XML broadcasts (contacts, RadioInfo)
    MacLoggerUdp,  // MacLoggerDX's UDP Broadcast reports
    LoggerTcp,     // logger commands over TCP (DXKeeper's, HRD's), as GridTracker sends them
    Rigctld,       // Hamlib's rigctld, asked for the radio's frequency, mode and PTT
    FileWatch,     // an ADIF file another program appends to
};
const char *protocolName(Protocol p);  // "UDP", "TCP", "rigctld", "file": what the card's subtitle says
bool usesPort(Protocol p);             // a port to listen on (or rigctld's to ask)

// What a program gives ADIF Lint: its pills on the card.
enum Gives : uint32_t {
    kQsos = 1u << 0,     // the QSOs it logs
    kRadio = 1u << 1,    // its radio's frequency and mode
    kDecodes = 1u << 2,  // what it decodes, as spots heard by your station (the Map's Spots layer)
    kSpots = 1u << 3,    // spots it reports
};

struct App {
    const char *id;        // "wsjtx": kept in the settings; never changed once released
    const char *name;      // "WSJT-X"
    const char *group;     // digital, logger, radio, file: Add Application's groups
    Protocol protocol;
    int port;              // its default port; 0 none
    uint32_t gives;
    const char *client;    // a WSJT-X-protocol program's sender Id begins with this ("WSJT-X", "JTDX", "JS8Call"); "" any
    const char *summary;   // a line on what it sends
    const char *setup;     // how to set the program up to send to ADIF Lint
    const char *symbol;    // its SF Symbol
};
const std::vector<App> &catalog();  // in Add Application's order
const App *find(std::string_view id);
const char *groupTitle(std::string_view group);  // "Digital modes", "Loggers", "Radio control", "Files"

struct Instance {
    std::string id;         // "a1": its settings' keys
    std::string app;        // the catalog's id
    bool on = true;
    int port = 0;           // 0: the program's default
    std::string multicast;  // WSJT-X's UDP: a multicast group to join (224.0.0.0 to 239.255.255.255), "" none
    std::string path;       // a watched file
    std::string address;    // rigctld: host:port
    bool radio = false;     // N1MM Logger+, MacLoggerDX: New QSO follows the radio it reports
};

using Get = std::function<std::string(const std::string &key)>;
using Set = std::function<void(const std::string &key, const std::string &value)>;

// The instances, in order. When "applications" was never written, Monitor's and Radio's settings of earlier versions
// become instances once: each source Monitor listened to (by its switch, or its default), each watched file, and
// rigctld when it was the radio; none for someone who never set Monitor up. `wsjtxLog` is WSJT-X's own log, so a
// watched copy of it becomes WSJT-X's log rather than any file.
std::vector<Instance> load(const Get &get, const std::string &wsjtxLog);
void save(const std::vector<Instance> &instances, const Set &set);
std::string newId(const std::vector<Instance> &instances);
Instance make(const App &app, const std::vector<Instance> &existing);  // a new instance with the program's defaults

// The port an instance uses: its own, else its program's (`testBase`: the tests' ports, base + the protocol's place
// among WSJT-X, ADIF, N1MM, TCP and MacLoggerDX; 0 none).
int portOf(const Instance &i, int testBase = 0);
// A problem with an instance's settings, or "": a port out of range, a multicast group that isn't one, no file.
std::string problem(const Instance &i);

// What Sync Activity opens: one listener for each protocol and port the instances that are on need, with the instances it
// serves (a WSJT-X listener joins the first multicast group they name).
struct Listener {
    Protocol protocol = Protocol::WsjtxUdp;
    int port = 0;
    std::string multicast;
    std::vector<std::string> instances;  // ids, in the instances' order
};
std::vector<Listener> listeners(const std::vector<Instance> &instances, int testBase = 0);
// The instance a message on `l` belongs to: on a WSJT-X listener, the one whose program's Id the sender's begins with
// ("WSJT-X - IC7300" is WSJT-X's; pass "JS8Call" for JS8Call's JSON, which has no Id), switched on or off, so that one
// switched off has its messages dropped; a sender none names, and every message on the other listeners, goes to the
// first instance there that is on. nullptr when none is on the listener's protocol and port.
const Instance *owner(const std::vector<Instance> &instances, const Listener &l, std::string_view clientId, int testBase = 0);

// A WSJT-X message's sender Id (its header's utf8 Id, NetworkMessage.hpp), "" when it isn't one.
std::string wsjtxClientId(std::string_view bytes);

}  // namespace adif::apps
