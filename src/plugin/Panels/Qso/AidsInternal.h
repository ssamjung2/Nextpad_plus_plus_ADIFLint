// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What Operating Aids' files share: Aids.mm's facts and choices; AidsBlocks.mm's blocks, made of them; AidsPanel.mm's panel, which
// shows the blocks; what they read of New QSO (QsoInternal.h); and the calls New QSO makes of them. The shell's calls are in
// AidsPanel.h.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Panels/Qso/AidsPanel.h"
#import "Panels/Qso/QsoInternal.h"
#import "UI/AidsView.h"
#import "UI/Theme.h"
#include "NppPluginInterfaceMac.h"
#include "adif_aids.h"
#include "adif_scripts.h"

#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace aidspanel {

namespace aids = adif::aids;
namespace sc = adif::scripts;

// New QSO's, which the aids read: its window and rows, a field's value, its last check.
using newqso::gNewQso;
using newqso::gQsoState;
using newqso::qsoValue;

/// An earlier QSO with the call, as Before lists it.
struct AidsEarlierQso {
    /// When (its date, and its time when there is one), its band and mode, the operator's name and QTH, the reports sent and
    /// received, and its NOTES and COMMENT.
    std::string when, band, mode, name, qth, sent, rcvd, notes;
};

/// A script as a step of the exchange.
struct AidsStep {
    /// The script's id, its name, its text written out, and the line naming its {VARIABLE}s with no value yet ("" when none).
    std::string id, title, text, missing;
};
/// What a line of the panel stands for when it is pressed.
struct AidsLine {
    /// Nothing, a step (by its place in AidsState::scripts), a suggestion (in AidsState::shown), or a part of Reference (its heading).
    enum Kind { Nothing, Step, Suggestion, BandPlan, QCodes } kind = Nothing;
    size_t index = 0;  ///< The step's or the suggestion's place.
};

/// Operating Aids' state, one for the plugin (gAids).
struct AidsState {
    bool hidden = false;                  ///< Hidden by Hide, until Show or until ADIF Lint starts again.
    std::string call;                     ///< The call they are for: CALL as it last settled (updateAids).
    std::string entered;                  ///< CALL as it was when the panel was opened or pressed: settled, whatever the lookup says.
    aids::Suggester suggester;            ///< The suggestions and their turns, kept from one call to the next.
    std::vector<aids::Suggestion> shown;  ///< The suggestions for the moment, whether or not the panel is high enough for them.
    std::vector<AidsStep> scripts;        ///< The scripts for the moment: the steps of the exchange.
    sc::Steps steps;                      ///< Which step is open, and which were copied.
    std::string stepsCall;                ///< The contact the steps are for: its call as it first settled.
    std::vector<AidsLine> lines;          ///< What each of the panel's lines stands for, by line.
    bool reference = false;               ///< Reference asked for with a contact in hand too, until ADIF Lint starts again.
    /// Whether Reference's band plan and Q-codes are open, until ADIF Lint starts again.
    bool bandPlanOpen = true, qCodesOpen = false;
    std::string earlierFor;               ///< The call the earlier QSOs were found for.
    uint64_t earlierEdit = 0;             ///< The log's edit count when they were found.
    intptr_t earlierBuffer = 0;           ///< The document they were found in.
    size_t earlier = 0;                   ///< How many earlier QSOs with the call this log has.
    /// Their notes, joined; and the last one's date, band and mode.
    std::string earlierNotes, lastQso;
    std::vector<AidsEarlierQso> history;  ///< The earlier QSOs, newest first.
    uint64_t syncEdit = 0;                ///< The log's edit count when its uploads were counted.
    intptr_t syncBuffer = 0;              ///< The document they were counted in.
    std::vector<std::string> services;    ///< The upload services the log uses (any QSO uploaded to them).
    size_t waiting = 0;                   ///< The QSOs not yet uploaded to them.
    /// Satellite: the fields of a QSO by the one in hand, which Use in New QSO fills.
    std::vector<std::pair<std::string, std::string>> satelliteFields;
};
/// Operating Aids' state (Aids.mm).
extern AidsState gAids;

/// The topics turned off for the activity, by id; when none was chosen, those off at first (stage of life, work and projects).
std::set<std::string> aidsTopicsOff(aids::Activity a);
/// Keeps the topics turned off for the activity ("-" for none, so that it reads as a choice).
void saveTopicsOff(aids::Activity a, const std::set<std::string> &off);
/// The suggestions dismissed, by id: every activity's.
std::set<std::string> aidsDismissed();
/// A choice kept as one of its ids (`v`, as stored): its index in `ids`, or `otherwise` when unset or not one.
int aidsChoice(const std::string &v, const std::vector<const char *> &ids, int otherwise);
/// The ids the look's choices are kept as, in their menus' order: the text sizes; the layouts (a list, cards, a status display: a
/// layout kept as "minimal" reads as the list); the fonts; the colours (plain, the activity's (kept as "style"), the accent, green,
/// amber, blue).
extern const std::vector<const char *> kAidsSizes, kAidsLayouts, kAidsFonts, kAidsColours;
/// How many earlier QSOs Before lists, as kept: none, the last, three, ten.
extern const std::vector<const char *> kAidsHistory;
/// How many earlier QSOs Before lists for the activity: at first three for Everyday and Hunting, the last one for Activating.
size_t aidsHistoryCount(aids::Activity a);
/// The aids' tint: nil (plain grey), the activity's own colour, the system accent, or the Clocks' green, amber or blue (a status
/// display's lit colour, Theme.h).
NSColor *aidsTint(aids::Activity a);
/// The Status Display's colours: the Clocks' green, amber or blue; plain, their white; else lit in the activity's colour or the
/// accent.
theme::StatusDisplayColours aidsDisplayColours(aids::Activity a);
/// Finds the earlier QSOs with the call in this log, into gAids; again only when the call, the document or its edits change.
void aidsEarlier(NppHandle h, const std::string &call);
/// Finds the upload services this log uses and the QSOs not yet uploaded to them, into gAids; again only when the log changes.
void aidsSync(NppHandle h);
/// A satellite's QSOs in this log: how many, and the last one's date.
struct AidsSatelliteQsos {
    size_t count = 0;
    std::string last;
};
/// This log's QSOs by the satellite `name` (adif::sat::nameKey); worked out again only when the name, the document or its edits change.
const AidsSatelliteQsos &aidsSatelliteQsos(NppHandle h, const std::string &name);
/// The satellite the aids are for: with a call in New QSO its SAT_NAME, else the one in hand on the Map, else SAT_NAME; "" none.
std::string aidsSatellite();
/// The field Note writes in: NOTES, else COMMENT; "" when New QSO asks for neither.
std::string aidsNoteField();
/// The mode group the scripts are for: the menu's choice, else New QSO's MODE and SUBMODE; none when neither says.
std::optional<sc::ModeGroup> aidsModeGroup();

/// The blocks as things are (AidsBlocks.mm): the panel's contents at this height. `moment`: what has happened in New QSO since the
/// last time; the suggestions move on at it only when they show.
ADIFAidsContents aidsContents(aids::Activity activity, aids::Height height, aids::Moment moment);
/// With the panel hidden: only what must follow the contact meanwhile (the suggestions move on at its moments), none of the log read
/// for what no one sees. aidsContents does the rest when the panel shows again.
void aidsFollow(aids::Activity activity, aids::Moment moment);

/// What you are doing, which the aids are for (Aids.mm): Activating while an activation or a contest runs; Hunting while New QSO's
/// contact is from the hunt (a spot used, in the Spots panel or on the Map, a station either shows from the hunt, or one the Map has
/// spotted); Satellite when New QSO's contact is by one, or one is in hand on the Map outside a contest and a spot used; else Everyday.
aids::Activity aidsActivity();
/// The harness's activity in place of what is going on, until it gives none (+[ADIFAidsPanel useActivityForTests:]).
void useActivityForTests(std::optional<aids::Activity> activity);
/// Whether a contest runs: Activating's help is then the contest's (aids::activityBit).
bool aidsContest();
/// The aids brought up to date (AidsPanel.mm): their blocks, in the room the panel has. `pause`: a natural pause; `logged`: a QSO was
/// just logged. While a call is being typed nothing changes: it counts once it settles as every panel of the contact has it
/// (currentqso::settled: its lookup answered, or a field of New QSO's left), or once the panel is opened or pressed for it. Hidden,
/// the aids only follow the contact, and are brought up to date when the panel shows again.
void updateAids(bool pause, bool logged);

}  // namespace aidspanel
