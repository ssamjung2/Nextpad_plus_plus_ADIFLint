// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' logic (Elmer): optional suggestions for the QSO in hand, for what you are doing (the activity: Everyday, Hunting,
// Activating or Satellite), from a curated, deterministic library (the traditional exchange in Everyday and Activating, and good practice in
// every activity, each from a source it names), chosen from what is known locally: the fields filled, the notes of this QSO and of
// earlier ones with the call, the prompts dismissed and the topics turned off. Nothing is fetched and nothing is learned. A
// suggestion is never a fact or a requirement: each can be skipped or dismissed, and its Note is only a few words put in NOTES to
// finish. Age and career are off until turned on. Activating's cues are facts about the station, kept apart from the suggestions;
// and the panel's blocks, planned for its height.
//
// See:       docs/design/OPERATING_STYLES_PLAN.md, "Human guidance and operating aids".
#pragma once

#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif::aids {

/// What you are doing, which Elmer follows: Activating while an activation runs, or a contest; Hunting when the contact in hand comes
/// from the hunt (a spot used, or a station on the air); Satellite when one is in hand (New QSO's SAT_NAME or PROP_MODE SAT, or chosen
/// on the Map); Everyday otherwise.
enum class Activity { Everyday, Hunting, Activating, Satellite };
/// How many activities there are.
constexpr int kActivityCount = 4;
/// An activity's id: "everyday", "hunting", "activating", "satellite" (in the view's identifiers).
std::string_view activityId(Activity a);
/// An activity's name in English, for tr(): "Everyday", "Hunting", "Activating", "Satellite".
const char *activityTitle(Activity a);
/// The name an activity's settings carry after their key (aidsLevelSocial...), an earlier name for it: Social for Everyday,
/// Chasing for Hunting, Portable for Activating, Satellite its own (stored keys: never renamed).
const char *activityKey(Activity a);

/// A suggestion's topic, which can be turned off as a whole.
enum class Category { NameQth, Report, Station, Conditions, Weather, Start, Interests, Clubs, Local, Qsl, Career, Age, Closing, Practice };
/// The number of categories.
constexpr int kCategoryCount = 14;

/// A category's id: "station", "weather"... (kept in ADIFLint.ini, in the topics turned off: never renamed).
std::string_view categoryId(Category c);
/// A category's title, in English for tr().
const char *categoryTitle(Category c);
/// Whether a category is on until turned off: every topic but age and career.
bool onAtFirst(Category c);

/// How many suggestions show at once, the same in every activity and as the menu says it: Off none (the rest of the aids still
/// show), Minimal 1, Standard 2, More 3.
enum class Level { Off, Minimal, Standard, More };
/// A level from its id: "off", "minimal", "standard", "more"; anything else Standard.
Level parseLevel(std::string_view s);
/// A level's id, as parseLevel reads it.
std::string_view levelId(Level l);
/// How many suggestions a level shows.
size_t shown(Level l);

/// When the suggestions move on to the next ones: at natural pauses (a new call, a QSO logged), only after each QSO, or only
/// when asked (Skip).
enum class Timing { Pauses, AfterQso, Manual };
/// A timing from its id: "pauses", "after", "manual"; anything else Pauses.
Timing parseTiming(std::string_view s);
/// A timing's id, as parseTiming reads it.
std::string_view timingId(Timing t);

/// What a prompt or a script is for, as bits (Prompt::activities, scripts::Script::activities): Everyday, an activation, Hunting,
/// a contest, and a satellite's pass. An activation's and a contest's are both Activating: the one for the activity that runs.
constexpr unsigned kEveryday = 1, kActivation = 2, kHunting = 4, kContest = 8, kSatellite = 16;
/// Activating's bits, as the script editor's tick says it: an activation's and a contest's.
constexpr unsigned kActivating = kActivation | kContest;
/// The bit of the prompts and scripts for now: Everyday's, Hunting's, Satellite's, or Activating's, a contest's while one runs (`contest`), else
/// an activation's.
unsigned activityBit(Activity a, bool contest);

/// One suggestion of the library.
struct Prompt {
    const char *id;     ///< stable, for Dismiss (kept in ADIFLint.ini: never renamed)
    Category category;  ///< its topic
    unsigned activities;  ///< what it is for: kEveryday, kActivation, kHunting, kContest, kSatellite
    const char *text;   ///< English, for tr(): a suggestion, never a requirement
    const char *note;   ///< English, for tr(): the words Note puts in NOTES to finish ("Antenna: "); "" none
    bool before = false;     ///< before a contact (no call yet), not during one
    unsigned modes = 0;      ///< the mode groups it is for (scripts::modeBit); 0 any
    const char *source = ""; ///< English, for tr(): where the practice comes from, said as why it shows; "" none
};
/// The library's prompts, in the order of a QSO.
const std::vector<Prompt> &library();

/// What is known of the QSO in hand and of the operator's choices, from which the suggestions are chosen.
struct Context {
    Activity activity = Activity::Everyday;  ///< what you are doing
    bool contest = false;                    ///< a contest runs: Activating's help is the contest's
    std::string call;                        ///< the call; empty before a contact
    bool name = false, qth = false, report = false;  ///< NAME, QTH and both reports filled
    std::string notes;                               ///< this QSO's NOTES and COMMENT
    std::string earlierNotes;                        ///< the notes of earlier QSOs with the call
    size_t earlier = 0;                              ///< how many earlier QSOs with the call
    std::set<std::string> dismissed;                 ///< prompt ids
    std::set<std::string> off;                       ///< category ids turned off
    std::vector<std::string> noteWords;              ///< each prompt's Note words as shown (translated), by library index
    Level level = Level::Standard;                   ///< how many show
    unsigned modes = 0;                              ///< the QSO's mode group (scripts::modeBit); 0 not known: any
    bool parkToPark = false;  ///< hunting park to park during an activation: its reminder (log both parks) first while it shows
};

/// A prompt chosen, with why it shows.
struct Suggestion {
    const Prompt *prompt = nullptr;  ///< the library's prompt
    std::string why;                 ///< when the reason isn't plain (translated); "" none
};
/// The suggestions for now, the first ones eligible in `order` (the library's prompts as they come up next, by library index;
/// empty: the library's order, a QSO's): without a call, only those for before a contact (listening first); with one, name and
/// QTH while either is empty, the report while one is, no topic the notes (this QSO's or earlier ones') already mention; only
/// those for the activity (activityBit), and for the mode when it is known. Neither dismissed prompts nor topics turned off; as many
/// as the level shows. Hunting park to park, its reminder (pota-p2p) first, wherever `order` has it.
std::vector<Suggestion> suggest(const Context &c, const std::vector<size_t> &order = {});

/// Whether there is nothing to suggest because of what you dismissed: bringing it back would bring a suggestion. (The others may be
/// covered by the notes.) False when there would be none anyway, and at Level::Off.
bool allDismissed(const Context &c);

/// What has happened in New QSO since the suggestions were last looked at.
enum class Moment {
    None,     ///< nothing to move on for: a field other than the call changed, a spot came
    Settled,  ///< the call isn't being typed any more (the lookup's answer, or its field left)
    Logged,   ///< a QSO was logged
};

/// The suggestions for the contact in hand, and their turns, kept from one call to the next. When the suggestions move on, those the
/// operator has seen since they last did go to the back, and a skipped one at once, so every other suggestion for the contact comes up
/// before any is seen again. One nobody saw, or that isn't eligible for this contact (its topic covered, another mode's), keeps its place.
class Suggester {
public:
    /// A suggester with the library's order and no contact yet.
    Suggester();
    /// The suggestions for `c` (its call settled, or none) at `moment`. `seen`: the operator sees them now (not in a closed panel,
    /// say). They move on when `timing` says so, seen now or not: at Pauses, when the contact changes and when a QSO is logged; at
    /// AfterQso, when one is logged; at Manual, never. Seen, they are chosen again without moving on when the contact or the activity
    /// changes, or, at Pauses, the call settles again (its topics may be covered now); else they stay as they were, to be read.
    /// Unseen, they are chosen again each time, so they are always this contact's.
    /// A call typed further is the same contact (W1A, where a pause in the typing caught it, then W1AW).
    const std::vector<Suggestion> &update(const Context &c, Timing timing, Moment moment, bool seen);
    /// Skip: this one to the back, the others as they are; chosen again at the next update.
    void skip(const Prompt &p);
    /// An option, Dismiss or Note changed what is eligible: chosen again at the next update, without moving on.
    void chooseAgain() { stale_ = true; }

private:
    void toTheBack(size_t prompt);

    std::vector<size_t> order_;      // library indexes, the next to come up first
    std::vector<Suggestion> shown_;
    std::vector<size_t> seen_;       // library indexes: seen since they last moved on, the first seen first
    std::string contact_;            // the settled call of the contact in hand, "" none
    bool stale_ = true;
    unsigned for_ = kEveryday;       // the activity's bit they were chosen for
};

/// Whether two settled calls are one contact: the same, or one typed further than the other (W1A, where a pause in the typing caught
/// it, then W1AW). No call is a contact of its own.
bool sameContact(std::string_view a, std::string_view b);

/// Whether `notes` already mention the category (its words, in English, or the prompt's Note words). Case is ignored.
bool mentioned(Category c, std::string_view notes, std::string_view noteWords = {});

/// Activating: the station's state, from which activatingCues makes its cues.
struct ActivatingState {
    /// An activation's progress at one reference.
    struct Count {
        std::string text;             ///< "US-1234 today: 7 of 10"
        size_t qsos = 0, needed = 0;  ///< the QSOs made and needed; needed 0: not known (no QSO with it yet)
    };
    std::vector<Count> activation;  ///< the activation's progress, a reference at a time; empty: none
    bool callEntered = false;       ///< a call in New QSO
    bool duplicate = false;         ///< the call already in this log on this band and mode today
    std::vector<std::string> missing;  ///< required fields still empty
    bool saved = true;                 ///< the log saved on this computer
    bool offline = false;              ///< Offline Mode on
    std::vector<std::string> services;  ///< the upload services this log uses
    size_t waiting = 0;                 ///< QSOs not yet uploaded to them
    bool spots = false;                 ///< the Map's spots on, fetched less often (a slow connection, Settings → General)
};
/// One of Activating's cues: a fact about the station.
struct Cue {
    /// What the cue is about.
    enum Kind { Activation, Ready, Duplicate, Saved, Sync, Offline, Spots } kind;
    std::string text;  ///< translated
    int severity = 0;  ///< 0 fine, 1 note, 2 warning
    size_t count = 0, needed = 0;  ///< an activation's QSOs made and needed
};
/// Activating's cues, in the order they matter in the field: the activation, ready to log, the duplicate check (both with a call
/// entered), saved, synced, Offline Mode and the spots.
std::vector<Cue> activatingCues(const ActivatingState &s);

// MARK: - The panel's blocks

/// The panel is six blocks in a fixed order: the activity's facts as a verdict or a count; the scripts, as steps (a satellite's: how to
/// work it); the fields to log (a satellite's); your QSOs with the call; the suggestions; the band plan and the Q-codes.
enum class Block { Now, SendNext, Log, Before, YouMight, Reference };
/// The number of blocks.
constexpr int kBlockCount = 6;
/// A block's id: "now", "send", "log", "before", "might", "reference" (in the view's identifiers).
std::string_view blockId(Block b);
/// A block's title, in English for tr().
const char *blockTitle(Block b);

/// How high the panel's visible area is, which decides how much each block shows. The same thresholds at every text size.
enum class Height { Short, Middle, Tall };
/// The heights between which the panel is Middle, in points: Short is under the first, Tall over the second.
constexpr double kMiddleFrom = 120, kMiddleTo = 320;
/// The height class of a visible area `points` high.
Height heightOf(double points);

/// What there is to show.
struct Known {
    Activity activity = Activity::Everyday;  ///< what you are doing
    Height height = Height::Middle;          ///< the panel's visible area
    bool contact = false;    ///< a call in New QSO
    size_t facts = 0;        ///< the activity's facts
    size_t steps = 0;        ///< the scripts for the activity, the mode and the moment
    bool noScripts = false;  ///< why there are none, to be said (no mode yet, or a mode whose program makes its own messages)
    bool log = false;        ///< fields to log are known (a satellite's)
    size_t history = 0;      ///< the most QSOs Before lists, as the menu says; 0: no Before
    size_t earlier = 0;      ///< your QSOs with the call
    size_t suggestions = 0;       ///< the suggestions there are
    bool allDismissed = false;    ///< none because of what was dismissed (allDismissed())
    bool reference = false;  ///< asked for, with a contact in hand too
};

/// How much of a block shows: one line; what its height allows; all of it.
enum class Size { OneLine, Brief, Full };
/// A block placed in the panel.
struct Placed {
    Block block;       ///< which block
    Size size;         ///< how much of it shows
    size_t items = 0;  ///< how many: facts, steps, earlier QSOs under Before's first line, suggestions
};
/// The panel's blocks, as plan() places them.
struct Plan {
    std::vector<Placed> blocks;  ///< in the order they show
    size_t waiting = 0;          ///< suggestions the panel is too short for, which its header counts
    /// Whether block `b` shows.
    bool has(Block b) const;
    /// Block `b` as placed, or null when it doesn't show.
    const Placed *find(Block b) const;
};
/// Which blocks show, in what order and at what size: a pure function of the activity, the height and what is known.
///   Now        one line; from 120 points every fact, the first as a banner or a count. Nothing in Everyday, where Before leads.
///   Send next  the next step, one line; from 120 the next open and one more; over 320 every step.
///   Log        from 120, one line; over 320 in full. Only a satellite's.
///   Before     from 120 (in Everyday always) one line; over 320 the newest QSOs under it too, three, or the last one or ten when the
///              menu says so.
///   You might  over 320 alone; under it `waiting` has their count.
///   Reference  from 120 with no contact in hand (not with a satellite in hand: the plans are HF's); over 320 when asked for too.
Plan plan(const Known &k);

/// The order Now's facts are said in, by their severities: what is wrong first, so it leads; the rest as they came, the most useful
/// first (the end of a short panel's one line may be cut). In Hunting what to note comes next: the form isn't where the spot says.
/// Elsewhere a note can stand for hours (QSOs waiting to upload), and would hide the count.
std::vector<size_t> factOrder(Activity activity, const std::vector<int> &severities);

}  // namespace adif::aids
