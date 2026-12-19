// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's senders: what other programs send Sync Activity (WSJT-X, N1MM, GridTracker), sent as they send it, over UDP and TCP
// to loopback ports only; WSJT-X's messages in its own layout; and a file's bytes. The declarations are in Harness.h.

#import "Harness.h"

void sendUdp(int port, const std::string &bytes) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sendto(fd, bytes.data(), bytes.size(), 0, (sockaddr *)&a, sizeof a);
    close(fd);
}
bool sendUdpUntil(int port, const std::string &bytes, const std::function<bool()> &seen, double seconds) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    do {
        sendUdp(port, bytes);
        if (waitUntil(seen, 0.5)) return true;
    } while (limit.timeIntervalSinceNow > 0);
    return false;
}
bool sendTcp(int port, const std::string &bytes) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bool ok = connect(fd, (sockaddr *)&a, sizeof a) == 0 && send(fd, bytes.data(), bytes.size(), 0) == (ssize_t)bytes.size();
    close(fd);
    return ok;
}
// WSJT-X's NetworkMessage.hpp layout: big endian; a string its length, then its UTF-8 bytes; a QDateTime its Julian day, its
// milliseconds after midnight, then its time spec (1: UTC).
void bigEndian(std::string &o, uint64_t v, int n) {
    for (int i = n - 1; i >= 0; --i) o.push_back((char)((v >> (8 * i)) & 0xff));
}
std::string qString(const std::string &s) {
    std::string o;
    bigEndian(o, s.size(), 4);
    return o + s;
}
std::string wsjtxMessage(uint32_t type) {
    std::string o;
    bigEndian(o, 0xadbccbda, 4);
    bigEndian(o, 3, 4);
    bigEndian(o, type, 4);
    return o + qString("WSJT-X");
}
std::string qDateTime(uint32_t ms) {
    std::string o;
    bigEndian(o, 2461323, 8);
    bigEndian(o, ms, 4);
    bigEndian(o, 1, 1);
    return o;
}
std::string wsjtxQsoLogged(const std::string &call, const std::string &mode, uint64_t hz, uint32_t onMs) {
    std::string o = wsjtxMessage(5) + qDateTime(onMs + 60000) + qString(call) + qString("FN31");
    bigEndian(o, hz, 8);
    o += qString(mode) + qString("-10") + qString("-12") + qString("30") + qString("") + qString("");
    o += qDateTime(onMs) + qString("") + qString("KW9D") + qString("EN52") + qString("") + qString("") + qString("");
    return o;
}
std::string fileText(const std::string &path) {
    NSData *d = [NSData dataWithContentsOfFile:@(path.c_str())];
    return d ? std::string((const char *)d.bytes, d.length) : std::string();
}

