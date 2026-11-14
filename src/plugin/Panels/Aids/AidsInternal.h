// What Operating Aids' two files share: Aids.mm's facts and choices, for AidsPanel.mm, from ADIFLint.mm's file
// scope (see PluginState.h).
#pragma once

#import <Cocoa/Cocoa.h>

#include "NppPluginInterfaceMac.h"
#include "adif_aids.h"
#include "adif_scripts.h"
#include "adif_styles.h"

#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace pluginstate {

namespace aids = adif::aids;
namespace sc = adif::scripts;

// An earlier QSO with the call, as Before lists it.
struct AidsEarlierQso {
    std::string when, band, mode, name, qth, sent, rcvd, notes;
};

struct AidsState {
    bool hidden = false;  // Hide: until ADIF Lint starts again
    size_t skip = 0;      // Skip pressed since the suggestions were chosen afresh
    std::string call;     // the call they are for
    bool chosen = false;  // chosen at least once
    std::vector<aids::Suggestion> shown;
    size_t facts = 0;                      // the rows before the suggestions
    std::vector<std::string> scriptIds;    // by row: a script's id ("" for the other rows), for its Dismiss
    // The earlier QSOs with the call in this log: how many, the last, their notes, the newest few.
    std::string earlierFor;
    uint64_t earlierEdit = 0;
    intptr_t earlierBuffer = 0;
    size_t earlier = 0;
    std::string earlierNotes, lastQso;
    std::vector<AidsEarlierQso> history;  // newest first
    // The log's uploads: the services it uses, and the QSOs not yet uploaded to them.
    uint64_t syncEdit = 0;
    intptr_t syncBuffer = 0;
    std::vector<std::string> services;
    size_t waiting = 0;
};
extern AidsState gAids;

std::string aidsKey(const char *what, adif::styles::OperatingStyle s);
std::set<std::string> aidsTopicsOff(adif::styles::OperatingStyle s);
void saveTopicsOff(adif::styles::OperatingStyle s, const std::set<std::string> &off);
std::set<std::string> aidsDismissed();
int aidsChoice(const std::string &key, const std::vector<const char *> &ids, int otherwise);
extern const std::vector<const char *> kAidsSizes, kAidsLayouts, kAidsFonts, kAidsColours;
extern const std::vector<const char *> kAidsHistory;
size_t aidsHistoryCount(adif::styles::OperatingStyle s);
NSColor *aidsTint(adif::styles::OperatingStyle s);
void aidsEarlier(NppHandle h, const std::string &call);
void aidsSync(NppHandle h);
std::string aidsNoteField();
std::optional<sc::ModeGroup> aidsModeGroup();

}  // namespace pluginstate
