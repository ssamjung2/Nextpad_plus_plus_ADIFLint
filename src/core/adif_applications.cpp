// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The programs ADIF Lint hears: see adif_applications.h. Its parts: the catalog (each setup line from the program's own
// documentation), the instances read and written (and the settings of earlier versions moved), and the listeners and the
// instance each message belongs to.
#include "adif_applications.h"

#include "adif_settings.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>

namespace adif::apps {
namespace {

// Each setup line is the user guide's (docs/reference/applications-and-sync.md, "Setting up the other programs"), from: the WSJT-X User Guide
// 3.2.0-rc1, section 6.5 Reporting (PDF pp.41-42: the UDP Server, a multicast group in it); WSJT-X's log, wsjtx_log.adi
// (the same guide, pp.45 and 120); JS8Call's Settings, Reporting; N1MM Logger+'s External UDP Broadcasts page
// (n1mmwp.hamdocs.com, read 2026-10-10); GridTracker's DXKeeper and HRD commands (its source, lib/adif.js); MacLoggerDX's
// Scripting and UDP help (dogparksoftware.com, read 2026-11-07); POTACAT's documentation (docs.potacat.com, read
// 2026-11-07); WaveLogGate's UDP Emit; Hamlib 4.7.2 rigctld(1), 21 June 2026 (TCP 4532 unless -t). HRD's QSO
// Forwarding format is undocumented: said so.
const std::vector<App> kCatalog = {
    {"wsjtx", "WSJT-X", "digital", Protocol::WsjtxUdp, 2237, kQsos | kDecodes, "WSJT-X",
     "Each QSO it logs, and what it decodes (the Map's spots heard by your station).",
     "In WSJT-X: Settings, Reporting, UDP Server 127.0.0.1 and this port. If GridTracker or JTAlert already listens on it, share the "
     "messages through a multicast group instead: the same group (239.255.0.0 to 239.255.255.255) in WSJT-X's UDP Server and here, with "
     "the loopback interface among WSJT-X's Outgoing interfaces.",
     "waveform"},
    {"jtdx", "JTDX", "digital", Protocol::WsjtxUdp, 2237, kQsos | kDecodes, "JTDX",
     "Each QSO it logs, and what it decodes; it sends WSJT-X's messages.",
     "In JTDX: Settings, Reporting, UDP Server 127.0.0.1 and this port, as WSJT-X's. JTDX and WSJT-X can share the port: each card "
     "counts its own program's messages.",
     "waveform.path"},
    {"js8call", "JS8Call", "digital", Protocol::WsjtxUdp, 2237, kQsos, "JS8Call",
     "Each QSO it logs, as its API's LOG.QSO message.",
     "In JS8Call: Settings, Reporting: tick Enable UDP Server API and set the UDP Server to 127.0.0.1 and this port. (Or use its N1MM "
     "option on port 2333 with ADIF over UDP.)",
     "text.bubble"},
    {"n1mm", "N1MM Logger+", "logger", Protocol::N1mmUdp, 12060, kQsos | kRadio, "",
     "Each contact as it is logged, corrected or deleted, and its radio.",
     "N1MM Logger+ runs on Windows: in Config, Config Ports, Broadcast Data, tick Contacts (and Radio, for its radio) and give this Mac's "
     "address and this port, such as 192.168.1.20:12060; then tick Accept from other computers above.",
     "list.bullet.rectangle"},
    {"maclogger", "MacLoggerDX", "logger", Protocol::MacLoggerUdp, 9932, kQsos | kRadio | kSpots, "",
     "Its Log Report as a QSO, and its Radio Report.",
     "In MacLoggerDX: Preferences, Station: tick UDP Broadcast. It sends its reports to your network's broadcast address every 5 seconds "
     "and when you log a QSO; ADIF Lint shares the port with fldigi or another listener.",
     "book.closed"},
    {"adif-udp", "ADIF over UDP", "logger", Protocol::AdifUdp, 2333, kQsos, "",
     "An ADIF record for each QSO: JS8Call's N1MM option, GridTracker logging to N1MM or Log4OM, and other programs that send ADIF.",
     "Have the program send each QSO it logs as ADIF over UDP to 127.0.0.1 and this port (2333 is the usual one).", "arrow.down.doc"},
    {"potacat", "POTACAT", "logger", Protocol::AdifUdp, 2333, kQsos, "",
     "Each QSO it logs, as ADIF over UDP.",
     "In POTACAT: Settings, Logging, Send Data to Logbook: choose Ham Radio Deluxe (ADIF over UDP to 127.0.0.1, port 2333). Avoid its "
     "WSJT-X option on 2237, which POTACAT itself listens on.",
     "leaf"},
    {"wavelog-gate", "Wavelog (WaveLogGate)", "logger", Protocol::AdifUdp, 2334, kQsos, "",
     "The ADIF of each QSO logged in your Wavelog, as WaveLogGate's UDP Emit sends it.",
     "WaveLogGate's UDP Emit sends to 127.0.0.1:2334; WaveLogGate itself listens on 2333, so keep this card on 2334. To send QSOs the "
     "other way, use Upload to Wavelog (Uploads & Confirmations).",
     "globe"},
    {"hrd", "Ham Radio Deluxe", "logger", Protocol::AdifUdp, 2333, kQsos, "",
     "Each QSO its logbook forwards over UDP.",
     "Ham Radio Deluxe runs on Windows: its Logbook's QSO Forwarding sends each QSO over UDP; point it at this Mac's address and this "
     "port, and tick Accept from other computers above. HRD doesn't publish the message's format and ADIF Lint reads ADIF records, so "
     "check that your first QSO arrives.",
     "house"},
    {"gridtracker", "GridTracker", "logger", Protocol::LoggerTcp, 52001, kQsos, "",
     "Each QSO it logs, as a DXKeeper or HRD Logbook command over TCP.",
     "In GridTracker: log to DXKeeper with address 127.0.0.1 and port 52000 (GridTracker sends DXKeeper's command to that port plus one, "
     "52001), or to HRD Logbook with port 52001. Logging to N1MM or Log4OM on port 2333 uses ADIF over UDP instead.",
     "map"},
    {"logger-tcp", "Logger commands over TCP", "logger", Protocol::LoggerTcp, 52001, kQsos, "",
     "QSOs sent as DXKeeper's or HRD Logbook's log commands over TCP.",
     "Point the program at 127.0.0.1 and this port, as it would DXKeeper or HRD Logbook.", "arrow.left.arrow.right"},
    {"rigctld", "Hamlib rigctld", "radio", Protocol::Rigctld, 4532, kRadio, "",
     "Your radio's frequency, mode and PTT, asked once a second.",
     "Start Hamlib's rigctld for your radio (rigctld -m <model> -r <device>): it listens on TCP 4532 unless started with -t. Many programs "
     "run a rigctld you can share; POTACAT runs its own on 4532. ADIF Lint only asks it for the frequency, mode and PTT; it never sets "
     "anything on the radio.",
     "slider.horizontal.3"},
    {"wsjtx-log", "WSJT-X's log file", "file", Protocol::FileWatch, 0, kQsos, "",
     "The QSOs WSJT-X adds to wsjtx_log.adi from now on.",
     "Nothing to set up: WSJT-X adds each QSO it logs to wsjtx_log.adi (in ~/Library/Application Support/WSJT-X). It works however many "
     "other programs use WSJT-X's messages; the same QSO from it and from WSJT-X's UDP Server is added once.",
     "doc.text"},
    {"adif-file", "An ADIF file", "file", Protocol::FileWatch, 0, kQsos, "",
     "The QSOs another program adds to a log file from now on.",
     "Choose the log file another program adds QSOs to; the QSOs it adds from now on are captured, not the ones already in it (Import "
     "adds those). It can't be the log Sync Activity writes into.",
     "doc.badge.plus"},
};

std::string trim(std::string s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string::npos ? std::string() : s.substr(b, e - b + 1);
}

std::vector<std::string> split(const std::string &s, char sep) {
    std::vector<std::string> out;
    size_t b = 0;
    while (b <= s.size()) {
        size_t e = s.find(sep, b);
        if (e == std::string::npos) e = s.size();
        if (e > b) out.push_back(trim(s.substr(b, e - b)));
        b = e + 1;
    }
    out.erase(std::remove(out.begin(), out.end(), std::string()), out.end());
    return out;
}

int number(const std::string &s) {
    char *end = nullptr;
    long v = std::strtol(s.c_str(), &end, 10);
    return end && *end == 0 && v > 0 && v < 65536 ? (int)v : 0;
}

// The protocol's place among the five sources of earlier versions (Sync Activity's, when it was Monitor); the tests' ports are
// base + it.
int legacyIndex(Protocol p) {
    switch (p) {
        case Protocol::WsjtxUdp: return 0;
        case Protocol::AdifUdp: return 1;
        case Protocol::N1mmUdp: return 2;
        case Protocol::LoggerTcp: return 3;
        case Protocol::MacLoggerUdp: return 4;
        default: return -1;
    }
}

bool multicastGroup(const std::string &g) {  // 224.0.0.0 to 239.255.255.255
    int a = 0, b = 0, c = 0, d = 0;
    char tail = 0;
    if (std::sscanf(g.c_str(), "%d.%d.%d.%d%c", &a, &b, &c, &d, &tail) != 4) return false;
    return a >= 224 && a <= 239 && b >= 0 && b <= 255 && c >= 0 && c <= 255 && d >= 0 && d <= 255;
}

}  // namespace

const char *protocolName(Protocol p) {
    switch (p) {
        case Protocol::LoggerTcp: return "TCP";
        case Protocol::Rigctld: return "rigctld";
        case Protocol::FileWatch: return "file";
        default: return "UDP";
    }
}

bool usesPort(Protocol p) { return p != Protocol::FileWatch; }

const std::vector<App> &catalog() { return kCatalog; }

const App *find(std::string_view id) {
    for (const App &a : kCatalog)
        if (id == a.id) return &a;
    return nullptr;
}

const char *groupTitle(std::string_view group) {
    if (group == "digital") return "Digital modes";
    if (group == "logger") return "Loggers";
    if (group == "radio") return "Radio control";
    if (group == "file") return "Files";
    return "Other";
}

std::vector<Instance> load(const Get &get, const std::string &wsjtxLog) {
    std::vector<Instance> out;
    std::string list = get(settings::applications.key());
    if (!list.empty() || get(settings::applicationsMoved.key()) == "1") {
        for (const std::string &id : split(list, ',')) {
            std::string key = settings::application.key() + id + ".";
            Instance i;
            i.id = id;
            i.app = get(key + "kind");
            if (!find(i.app)) continue;  // a program this version doesn't know
            i.on = get(key + "on") != "0";
            i.port = number(get(key + "port"));
            i.multicast = trim(get(key + "multicast"));
            i.path = get(key + "path");
            i.address = trim(get(key + "address"));
            i.radio = get(key + "radio") == "1";
            out.push_back(std::move(i));
        }
        return out;
    }
    // Earlier versions: Sync Activity's sources and watched files (when it was Monitor), Radio's source. Only for someone who set
    // them up.
    bool used = false;
    for (const settings::Spec *s : settings::kMonitorSetUp) used |= !get(s->key).empty();
    if (!used) return out;
    std::string radio = get(settings::radioSource.key());
    auto add = [&](const char *app, const char *enableKey, const char *portKey, bool byDefault) {
        std::string v = get(enableKey);
        if (!(v.empty() ? byDefault : v == "1")) return;
        Instance i = make(*find(app), out);
        i.port = number(get(portKey));
        if (std::string(app) == "wsjtx") i.multicast = trim(get(settings::monitorMulticast.key()));
        if ((std::string(app) == "maclogger" && radio == "maclogger") || (std::string(app) == "n1mm" && radio == "n1mm")) i.radio = true;
        out.push_back(std::move(i));
    };
    add("wsjtx", settings::monitorWsjtx.key(), settings::monitorWsjtxPort.key(), true);
    add("adif-udp", settings::monitorAdif.key(), settings::monitorAdifPort.key(), true);
    add("n1mm", settings::monitorN1mm.key(), settings::monitorN1mmPort.key(), false);
    add("logger-tcp", settings::monitorTcp.key(), settings::monitorTcpPort.key(), false);
    add("maclogger", settings::monitorMaclogger.key(), settings::monitorMacloggerPort.key(), false);
    for (const std::string &f : split(get(settings::monitorFiles.key()), '|')) {
        Instance i = make(*find(f == wsjtxLog ? "wsjtx-log" : "adif-file"), out);
        i.path = f;
        out.push_back(std::move(i));
    }
    if (radio == "rigctld") {
        Instance i = make(*find("rigctld"), out);
        i.address = trim(get(settings::radioRigctld.key()));
        out.push_back(std::move(i));
    }
    return out;
}

void save(const std::vector<Instance> &instances, const Set &set) {
    std::string list;
    for (const Instance &i : instances) {
        list += (list.empty() ? "" : ",") + i.id;
        std::string key = settings::application.key() + i.id + ".";
        set(key + "kind", i.app);
        set(key + "on", i.on ? "1" : "0");
        set(key + "port", i.port > 0 ? std::to_string(i.port) : "");
        set(key + "multicast", i.multicast);
        set(key + "path", i.path);
        set(key + "address", i.address);
        set(key + "radio", i.radio ? "1" : "");
    }
    set(settings::applications.key(), list);
    set(settings::applicationsMoved.key(), "1");  // an empty list stays empty: the settings of earlier versions aren't read again
}

std::string newId(const std::vector<Instance> &instances) {
    for (int n = 1;; ++n) {
        std::string id = "a" + std::to_string(n);
        if (std::none_of(instances.begin(), instances.end(), [&](const Instance &i) { return i.id == id; })) return id;
    }
}

Instance make(const App &app, const std::vector<Instance> &existing) {
    Instance i;
    i.id = newId(existing);
    i.app = app.id;
    i.on = true;
    if (app.protocol == Protocol::Rigctld) i.address = "127.0.0.1:" + std::to_string(app.port);
    return i;
}

int portOf(const Instance &i, int testBase) {
    const App *a = find(i.app);
    if (!a || !usesPort(a->protocol)) return 0;
    if (a->protocol == Protocol::Rigctld) {
        size_t colon = i.address.rfind(':');
        int p = colon == std::string::npos ? 0 : number(i.address.substr(colon + 1));
        return p ? p : a->port;
    }
    if (i.port > 0) return i.port;
    int k = legacyIndex(a->protocol);
    return testBase > 0 && k >= 0 ? testBase + k : a->port;
}

std::string problem(const Instance &i) {
    const App *a = find(i.app);
    if (!a) return "a program this version doesn't know";
    if (a->protocol == Protocol::FileWatch && i.path.empty()) return "no file chosen";
    if (!i.multicast.empty() && !multicastGroup(i.multicast))
        return i.multicast + " is not a multicast group (224.0.0.0 to 239.255.255.255)";
    if (a->protocol == Protocol::Rigctld && !i.address.empty() && i.address.find(':') == std::string::npos)
        return "the address needs a port (host:port)";
    return {};
}

std::vector<Listener> listeners(const std::vector<Instance> &instances, int testBase) {
    std::vector<Listener> out;
    for (const Instance &i : instances) {
        const App *a = find(i.app);
        if (!i.on || !a || !problem(i).empty()) continue;
        if (a->protocol == Protocol::Rigctld || a->protocol == Protocol::FileWatch) continue;  // asked by Radio.mm; watched, not listened to
        int port = portOf(i, testBase);
        auto it = std::find_if(out.begin(), out.end(), [&](const Listener &l) { return l.protocol == a->protocol && l.port == port; });
        if (it == out.end()) {
            Listener l;
            l.protocol = a->protocol;
            l.port = port;
            out.push_back(l);
            it = out.end() - 1;
        }
        it->instances.push_back(i.id);
        if (a->protocol == Protocol::WsjtxUdp && it->multicast.empty()) it->multicast = i.multicast;
    }
    return out;
}

const Instance *owner(const std::vector<Instance> &instances, const Listener &l, std::string_view clientId, int testBase) {
    const Instance *first = nullptr, *firstOn = nullptr, *generic = nullptr;
    for (const Instance &i : instances) {
        const App *a = find(i.app);
        if (!a || a->protocol != l.protocol || portOf(i, testBase) != l.port) continue;
        if (!first) first = &i;
        if (i.on && !firstOn) firstOn = &i;
        if (l.protocol != Protocol::WsjtxUdp) continue;
        std::string_view prefix = a->client;
        if (!prefix.empty() && clientId.substr(0, prefix.size()) == prefix) return &i;  // its own program, on or off
        if (prefix.empty() && !generic) generic = &i;
    }
    // Another program on the port (MSHV, say), or a protocol that can't tell its senders apart: the first switched on.
    return generic ? generic : firstOn ? firstOn : first;
}

std::string wsjtxClientId(std::string_view b) {
    auto u32 = [&](size_t at) -> uint32_t {
        if (at + 4 > b.size()) return 0;
        return (uint32_t)(unsigned char)b[at] << 24 | (uint32_t)(unsigned char)b[at + 1] << 16 | (uint32_t)(unsigned char)b[at + 2] << 8 |
               (uint32_t)(unsigned char)b[at + 3];
    };
    if (b.size() < 16 || u32(0) != 0xadbccbdau) return {};
    uint32_t len = u32(12);
    if (len == 0xffffffffu || 16 + (size_t)len > b.size()) return {};
    return std::string(b.substr(16, len));
}

}  // namespace adif::apps
