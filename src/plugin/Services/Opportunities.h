// The Map's spots as the other panels ask about them (Operating Aids, New QSO, the Static Map): a table of the Map's calls,
// which the shell fills, and what the Map posts when its operating style or its opportunities change.
#pragma once

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#include <cstddef>
#include <string>
#include <utility>
#include <vector>

#ifdef __OBJC__
// Posted by the Map (its names defined here, beside the table): its operating style changed (or a change was undone), and
// New QSO's Operating Aids follow;
extern NSString *const ADIFOperatingStyleChangedNotification;
extern NSString *const ADIFOpportunitiesChangedNotification;  // Chasing's opportunities ranked afresh (the spots, or Next)
#endif

namespace opportunities {

// What Operating Aids say in the Chasing style for New QSO's call (empty: the next opportunity).
struct ChaseLine {
    std::string text;
    int severity = 0;    // 0 a fact, 1 a note, 2 a warning
    std::string symbol;  // an SF Symbol's name
    bool next = false;   // the next opportunity: its Next chooses it
};

// The Map's calls (Panels/Map/Map.h says what each answers), set by the shell before anything asks.
struct Calls {
    std::vector<ChaseLine> (*chaseLines)(const std::string &call, const std::string &freqMHz, const std::string &mode);
    bool (*nextOpportunity)(int step);
    std::vector<std::pair<std::string, std::string>> (*spotInfoFor)(const std::string &call, size_t most);
    bool (*spotPlaceFor)(const std::string &call, double *lat, double *lon, std::string *grid);
    std::string (*stationHome)();
};
void setCalls(const Calls &calls);

// Each through the table. A call the shell hasn't set (it sets them first, in setInfo) answers nothing: no lines, no
// opportunity, no spot, no home.
std::vector<ChaseLine> chaseLines(const std::string &call, const std::string &freqMHz, const std::string &mode);
bool nextOpportunity(int step);
std::vector<std::pair<std::string, std::string>> spotInfoFor(const std::string &call, size_t most);
bool spotPlaceFor(const std::string &call, double *lat, double *lon, std::string *grid);
std::string stationHome();

}  // namespace opportunities
