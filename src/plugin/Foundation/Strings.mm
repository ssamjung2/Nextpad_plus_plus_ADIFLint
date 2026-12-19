// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Text between the plugin and the core: see Strings.h.
#import "Foundation/Strings.h"
#include "adif_tools.h"

NSString *ADIFString(const std::string &s) {
    NSString *r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
    return r ?: [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSISOLatin1StringEncoding];
}

std::string ADIFStd(NSString *s) {
    const char *p = s.UTF8String;
    return p ? std::string(p) : std::string();
}

int ADIFNaturalCompare(const std::string &a, const std::string &b) { return adif::naturalCompare(a, b); }

std::string ADIFJoined(const std::vector<std::string> &v, const char *sep) {
    std::string out;
    for (const std::string &s : v) out += (out.empty() ? "" : sep) + s;
    return out;
}
