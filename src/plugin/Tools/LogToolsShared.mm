// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The log tools' shared helpers: see Tools/LogToolsInternal.h.
#import "Tools/LogToolsInternal.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "Scintilla.h"
#include "adif_tools.h"

#include <algorithm>
#include <cstdlib>
#include <set>

using namespace adifhost;

namespace logtools::internal {

const std::vector<std::vector<std::string>> kNoRows;

std::vector<int> allRecords(const adif::DocModel &m) {
    std::vector<int> out;
    for (size_t i = 0; i < m.groups.size(); ++i)
        if (!m.groups[i].header) out.push_back((int)i);
    return out;
}

// An empty selection touches the record whose span holds the caret, its ends included; a selection, every record it
// overlaps.
std::vector<int> selectionRecords(NppHandle h, const adif::DocModel &m) {
    size_t b = (size_t)sci(h, SCI_GETSELECTIONSTART), e = (size_t)sci(h, SCI_GETSELECTIONEND);
    std::vector<int> out;
    for (size_t i = 0; i < m.groups.size(); ++i) {
        const adif::ModelGroup &g = m.groups[i];
        if (g.header) continue;
        size_t gb = adif::groupStart(m, g), ge = adif::groupEnd(m, g);
        bool touch = b == e ? (gb <= b && b <= ge) : (gb < e && ge > b);
        if (touch) out.push_back((int)i);
    }
    return out;
}

NSString *tilde(const std::string &path) { return [ADIFString(path) stringByAbbreviatingWithTildeInPath]; }

NSArray<NSString *> *nsList(const std::vector<std::string> &v) {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:v.size()];
    for (const std::string &s : v) [a addObject:ADIFString(s)];
    return a;
}

std::vector<std::string> fieldChoices(std::string_view text, const adif::DocModel &m) {
    std::vector<std::string> out;
    std::set<std::string> seen;
    for (const adif::Record &r : adif::records(text, m))
        for (const auto &f : r.fields)
            if (seen.insert(f.first).second) out.push_back(f.first);
    std::sort(out.begin(), out.end());
    for (const std::string &n : adif::fieldNameChoices(m, false))
        if (n != "EOR" && seen.insert(n).second) out.push_back(n);
    return out;
}

long parseLong(NSTextField *f) {
    std::string s = ADIFStd(f.stringValue);
    char *end = nullptr;
    long v = std::strtol(s.c_str(), &end, 10);
    return end && *end == 0 ? v : 0;
}

bool isInteger(NSTextField *f) {
    std::string s = ADIFStd(f.stringValue);
    if (s.empty()) return true;
    char *end = nullptr;
    std::strtol(s.c_str(), &end, 10);
    return end && *end == 0;
}

}  // namespace logtools::internal
