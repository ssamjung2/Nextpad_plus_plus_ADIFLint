// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's spots as the other panels ask about them (Operating Aids, New QSO, the Static Map, the QSO being logged, Settings'
// Map Display page): a table of the Map's calls, which the shell fills, so they ask without importing the Map; and the name of
// what the Map posts when its opportunities change.
//
// Notifications: ADIFOpportunitiesChangedNotification (posted by the Map).
#pragma once

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#include <cstddef>
#include <string>
#include <utility>
#include <vector>

#ifdef __OBJC__
/// Posted by the Map (its name defined here, beside the table) when Chasing's opportunities are ranked afresh (the spots changed,
/// or Next chose another): Operating Aids, the Static Map and the Map's contact in hand follow. An operating style chosen is a
/// setting's change (ADIFSettingChangedNotification), not this.
extern NSString *const ADIFOpportunitiesChangedNotification;
#endif

namespace opportunities {

/// A line of what Operating Aids say in the Chasing style: about New QSO's call, or about the next opportunity.
struct ChaseLine {
    std::string text;    ///< the line, translated
    int severity = 0;    ///< 0 a fact, 1 a note, 2 a warning
    std::string symbol;  ///< an SF Symbol's name
    bool next = false;   ///< the line about the next opportunity: its Next chooses it
};

/// The Map's calls (Panels/Map/Map.h says what each answers), set by the shell before anything asks.
struct Calls {
    std::vector<ChaseLine> (*chaseLines)(const std::string &call, const std::string &freqMHz, const std::string &mode);
    bool (*nextOpportunity)(int step);
    std::vector<std::pair<std::string, std::string>> (*spotInfoFor)(const std::string &call, size_t most);
    bool (*spotPlaceFor)(const std::string &call, double *lat, double *lon, std::string *grid);
    std::string (*stationHome)();
};
/// Sets the table: the shell does it (ADIFLint.mm, as it routes the content's events) before anything asks.
void setCalls(const Calls &calls);

// Each asks through the table. A call the shell hasn't set answers nothing: no lines, no opportunity, no spot, no home.

/// What Operating Aids say in the Chasing style for a call on a frequency (MHz) and mode: the call's lines if it is spotted,
/// then the next opportunity's.
std::vector<ChaseLine> chaseLines(const std::string &call, const std::string &freqMHz, const std::string &mode);
/// Chooses the opportunity after the spot chosen on the Map (the best when none is; step -1: the one before); false, with a
/// beep, when there is none.
bool nextOpportunity(int step);
/// The newest spot of a call on the Map, in short: its first `most` rows (what to tune, why it's worth having, its park, how
/// fresh), as label and value; none when it isn't spotted.
std::vector<std::pair<std::string, std::string>> spotInfoFor(const std::string &call, size_t most);
/// Where the newest spot of a call places it, and its grid ("" when the spot gives none); false when it isn't spotted.
bool spotPlaceFor(const std::string &call, double *lat, double *lon, std::string *grid);
/// Your station's grid as the Map has it (Your Station's, else the log's most used MY_GRIDSQUARE); "" when none.
std::string stationHome();

}  // namespace opportunities
