// What Operating Aids' files share: Aids.mm's facts and choices; AidsBlocks.mm's blocks, made of them; AidsPanel.mm's panel, which shows
// the blocks; what they read of New QSO (QsoInternal.h); and the calls New QSO makes of them.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Panels/Qso/AidsPanel.h"
#import "Panels/Qso/QsoInternal.h"
#import "UI/AidsView.h"
#import "UI/Theme.h"
#include "NppPluginInterfaceMac.h"
#include "adif_aids.h"
#include "adif_scripts.h"
#include "adif_styles.h"

#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace aidspanel {

namespace aids = adif::aids;
namespace sc = adif::scripts;

// New QSO's, which the Aids read: its window and rows, a field's value, its last check.
using newqso::gNewQso;
using newqso::gQsoState;
using newqso::qsoValue;

// An earlier QSO with the call, as Before lists it.
struct AidsEarlierQso {
    std::string when, band, mode, name, qth, sent, rcvd, notes;
};

// A script as a step of the exchange: its id, its name, its text written out, and the {VARIABLE}s with no value yet, as it is said.
struct AidsStep {
    std::string id, title, text, missing;
};
// What a line of the panel stands for, when it is pressed: a step (by its place in AidsState::scripts), a suggestion (in
// AidsState::shown) or a part of Reference.
struct AidsLine {
    enum Kind { Nothing, Step, Suggestion, BandPlan, QCodes } kind = Nothing;
    size_t index = 0;
};

struct AidsState {
    bool hidden = false;  // Hide: until ADIF Lint starts again
    std::string call;     // the call they are for: CALL as it last settled (updateAids)
    std::string entered;  // CALL as it was when its field was left, or the panel opened or pressed: settled, whatever the lookup says
    aids::Suggester suggester;            // the suggestions and their turns, kept from one call to the next
    std::vector<aids::Suggestion> shown;  // those for now, whether or not the panel is high enough for them
    std::vector<AidsStep> scripts;        // the scripts for now, the steps of the exchange
    sc::Steps steps;                      // which of them is open, and which were copied
    std::string stepsCall;                // the contact the steps are for: its call as it first settled
    std::vector<AidsLine> lines;          // by the panel's line
    bool reference = false;               // Reference asked for with a contact in hand too: until ADIF Lint starts again
    bool bandPlanOpen = true, qCodesOpen = false;  // Reference's parts, likewise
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

std::string aidsStyleKey(adif::styles::OperatingStyle s);  // what a style's own aids settings are kept under: "Social"
std::set<std::string> aidsTopicsOff(adif::styles::OperatingStyle s);
void saveTopicsOff(adif::styles::OperatingStyle s, const std::set<std::string> &off);
std::set<std::string> aidsDismissed();
int aidsChoice(const std::string &v, const std::vector<const char *> &ids, int otherwise);
extern const std::vector<const char *> kAidsSizes, kAidsLayouts, kAidsFonts, kAidsColours;
extern const std::vector<const char *> kAidsHistory;
size_t aidsHistoryCount(adif::styles::OperatingStyle s);
NSColor *aidsTint(adif::styles::OperatingStyle s);
theme::StatusDisplayColours aidsDisplayColours(adif::styles::OperatingStyle s);
void aidsEarlier(NppHandle h, const std::string &call);
void aidsSync(NppHandle h);
std::string aidsNoteField();
std::optional<sc::ModeGroup> aidsModeGroup();

// The blocks as things are (AidsBlocks.mm): the panel's contents at this height. `moment`: what has happened in New QSO since the last
// time; the suggestions move on at it only when they show.
ADIFAidsContents aidsContents(adif::styles::OperatingStyle style, aids::Height height, aids::Moment moment);
// With the panel hidden: only what must follow the contact meanwhile (the suggestions move on at its moments), none of the log read
// for what no one sees. aidsContents does the rest when the panel shows again.
void aidsFollow(adif::styles::OperatingStyle style, aids::Moment moment);

// What New QSO calls: the operating style the aids are for (Aids.mm), and the aids brought up to date (AidsPanel.mm).
std::optional<adif::styles::OperatingStyle> aidsStyle();
void updateAids(bool pause, bool logged);

}  // namespace aidspanel
