// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The radio: see Radio.h. Its parts: the state and status kept, the rigctld link on its own queue, and the functions Radio.h
// declares.
#import "Services/Radio.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/PluginHost.h"

#include <arpa/inet.h>
#include <netdb.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <cstdlib>
#include <cstring>

NSString *const ADIFRadioChangedNotification = @"ADIFRadioChangedNotification";

using namespace adifhost;

namespace radio {
namespace {

constexpr double kPollSeconds = 1;     // rigctld is asked once a second
constexpr double kRetrySeconds = 5;    // after it didn't answer
constexpr double kStaleSeconds = 30;   // a broadcast state this old is forgotten

struct State {
    adif::RadioState state;
    std::string status;
    int severity = -1;
    double heard = 0;           // when the state last came
    unsigned generation = 0;    // a rigctld poll belongs to this run
    bool polling = false;
    int fd = -1;                // the rigctld connection, kept between polls (only on the poll queue)
    dispatch_queue_t queue = nil;
} r;

double now() { return CFAbsoluteTimeGetCurrent(); }

void changed() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFRadioChangedNotification object:nil]; }

void setStatus(const std::string &text, int severity) {
    if (text == r.status && severity == r.severity) return;
    r.status = text;
    r.severity = severity;
    changed();
}

std::string describe(const adif::RadioState &s, const char *from) {
    std::string t = adif::mhzText(s.hz) + " MHz";
    if (!s.mode.empty()) t += " " + (s.submode.empty() ? s.mode : s.submode);
    if (s.txHz && s.txHz != s.hz) t += ", " + trf("TX {freq}", {{"freq", adif::mhzText(s.txHz)}});
    if (s.ptt == 1) t += ", " + tr("transmitting");
    return t + " (" + from + ")";
}

const char *sourceName(Source s) {
    switch (s) {
        case kRigctld: return "rigctld";
        case kMacLogger: return "MacLoggerDX";
        case kN1mm: return "N1MM Logger+";
        case kOff: break;
    }
    return "";
}

void take(const adif::RadioState &s, Source from) {
    bool differs = s.hz != r.state.hz || s.txHz != r.state.txHz || s.mode != r.state.mode || s.submode != r.state.submode || s.ptt != r.state.ptt;
    r.state = s;
    r.heard = now();
    std::string text = describe(s, sourceName(from));
    if (differs || text != r.status) {
        r.status = text;
        r.severity = -1;
        changed();
    }
}

#pragma mark - rigctld

// rigctld is asked on its own serial queue: a blocking socket with short timeouts (1.5 seconds to send or receive).

bool hostPort(const std::string &address, std::string *host, std::string *port) {
    std::string a = address;
    while (!a.empty() && a.back() == ' ') a.pop_back();
    while (!a.empty() && a.front() == ' ') a.erase(a.begin());
    size_t colon = a.rfind(':');
    *host = colon == std::string::npos ? a : a.substr(0, colon);
    *port = colon == std::string::npos ? "4532" : a.substr(colon + 1);
    if (host->empty()) *host = "127.0.0.1";
    return !port->empty() && port->find_first_not_of("0123456789") == std::string::npos && std::atoi(port->c_str()) > 0 &&
           std::atoi(port->c_str()) < 65536;
}

int connectTo(const std::string &address, std::string *why) {
    std::string host, port;
    if (!hostPort(address, &host, &port)) {
        *why = trf("{address} isn't a host and port, such as 127.0.0.1:4532", {{"address", address}});
        return -1;
    }
    addrinfo hints{}, *res = nullptr;
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host.c_str(), port.c_str(), &hints, &res) != 0 || !res) {
        *why = trf("can't find {host}", {{"host", host}});
        return -1;
    }
    int fd = -1;
    for (addrinfo *ai = res; ai && fd < 0; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        timeval tv{1, 500000};
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
        int on = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
        if (connect(fd, ai->ai_addr, ai->ai_addrlen) != 0) {
            close(fd);
            fd = -1;
        }
    }
    freeaddrinfo(res);
    if (fd < 0) *why = trf("nothing answers at {address}: is rigctld running?", {{"address", host + ":" + port}});
    return fd;
}

// One poll: the three get commands, and their answers. False (with why) when the connection failed.
bool ask(const std::string &address, adif::RadioState *out, std::string *why) {
    if (r.fd < 0) r.fd = connectTo(address, why);
    if (r.fd < 0) return false;
    std::string req = adif::rigctldRequest();
    if (send(r.fd, req.data(), req.size(), 0) != (ssize_t)req.size()) {
        close(r.fd), r.fd = -1;
        *why = tr("rigctld closed the connection");
        return false;
    }
    std::string reply;
    char buf[2048];
    for (;;) {
        adif::RadioState s;
        if (adif::parseRigctldReply(reply, &s) >= 3) {
            *out = s;
            return true;
        }
        ssize_t n = recv(r.fd, buf, sizeof buf, 0);
        if (n <= 0 || reply.size() > 16384) {
            close(r.fd), r.fd = -1;
            *why = n == 0 ? tr("rigctld closed the connection") : tr("rigctld didn't answer");
            return false;
        }
        reply.append(buf, (size_t)n);
    }
}

void poll(unsigned generation) {
    if (generation != r.generation || source() != kRigctld) {
        r.polling = false;
        return;
    }
    std::string address = rigctldAddress();
    dispatch_async(r.queue, ^{
        adif::RadioState s;
        std::string why;
        bool ok = ask(address, &s, &why);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != r.generation) return;
            if (ok) take(s, kRigctld);
            else setStatus(trf("rigctld: {why}", {{"why", why}}), 2);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((ok ? kPollSeconds : kRetrySeconds) * NSEC_PER_SEC)), dispatch_get_main_queue(),
                           ^{ poll(generation); });
        });
    });
}

void restart() {
    ++r.generation;
    r.state = {};
    r.heard = 0;
    if (r.queue) dispatch_async(r.queue, ^{
            if (r.fd >= 0) close(r.fd), r.fd = -1;
        });
    switch (source()) {
        case kOff: setStatus(tr("Off"), 0); return;
        case kRigctld:
            if (!r.queue) r.queue = dispatch_queue_create("ADIFLint.radio", DISPATCH_QUEUE_SERIAL);
            setStatus(trf("Asking rigctld at {address}…", {{"address", rigctldAddress()}}), 1);
            r.polling = true;
            poll(r.generation);
            return;
        case kMacLogger:
            setStatus(tr("Waiting for MacLoggerDX's Radio Report: turn on its UDP Broadcast, and press Start in Sync Activity."), 1);
            return;
        case kN1mm:
            setStatus(tr("Waiting for N1MM Logger+'s RadioInfo: tick Radio in its Broadcast Data, and press Start in Sync Activity."), 1);
            return;
    }
}

}  // namespace

#pragma mark - The source, the state and the status

Source source() {
    std::string v = settings::radioSource.get();
    return v == "rigctld" ? kRigctld : v == "maclogger" ? kMacLogger : v == "n1mm" ? kN1mm : kOff;
}

void setSource(Source s) {
    if (s == source() && !r.status.empty()) return;
    settings::radioSource.set(s == kRigctld ? "rigctld" : s == kMacLogger ? "maclogger" : s == kN1mm ? "n1mm" : "");
    restart();
}

std::string rigctldAddress() {
    return settings::radioRigctld.get();  // empty: its default
}

void setRigctldAddress(const std::string &hostPort) {
    if (hostPort == rigctldAddress()) return;
    settings::radioRigctld.set(hostPort);
    if (source() == kRigctld) restart();
}

bool follow() { return settings::radioFollow.get(); }
void setFollow(bool on) { settings::radioFollow.set(on); }

const adif::RadioState &state() {
    ADIF_ASSERT_MAIN("the radio's state read (radio::state)");
    if (source() != kRigctld && r.heard && now() - r.heard > kStaleSeconds) {  // the broadcasts stopped
        r.state = {};
        r.heard = 0;
        r.status = trf("Nothing from {source} for {n} seconds.", {{"source", sourceName(source())}, {"n", std::to_string((int)kStaleSeconds)}});
        r.severity = 1;
    }
    return r.state;
}

std::string status() {
    state();
    return r.status.empty() ? tr("Off") : r.status;
}

int statusSeverity() { return r.severity; }

void reported(Source from, const adif::RadioState &s) {
    ADIF_ASSERT_MAIN("the radio's state reported (radio::reported)");
    if (from == source() && s.any()) take(s, from);
}

void startIfWanted() {
    if (source() != kOff) restart();
}

void shutdown() {
    ++r.generation;
    if (r.queue) dispatch_sync(r.queue, ^{
            if (r.fd >= 0) close(r.fd), r.fd = -1;
        });
}

}  // namespace radio
