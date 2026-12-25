// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' scripts: what you might send or say at a step of a contact, written out with your station's facts and
// the QSO's fields ({MYCALL}, {CALL}, {RST_SENT}...), for the mode in use (phone, CW, RTTY, PSK and the other keyboard
// modes, or JS8Call) and the activity (adif_aids.h's activity bits). A script is text for the operator to read, copy
// or change: nothing is sent or keyed.
//
// Built in (adif_scripts.cpp names each group's source and when it was read), each one editable, or removed, or hidden
// from Operating Aids; and your own. The scripts file (ADIFLint-scripts.adi in the config folder, ADIF records like the
// profiles file) keeps only what differs from the built-ins, and yours.
#pragma once

#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif::scripts {

/// The modes a script is for, in groups: phone, CW, RTTY, PSK and the other keyboard modes, and JS8Call.
enum class ModeGroup { Phone, Cw, Rtty, Psk, Js8 };
/// How many mode groups there are.
constexpr int kModeGroupCount = 5;
/// A mode group's bit in a Script's modes.
constexpr unsigned modeBit(ModeGroup g) { return 1u << (unsigned)g; }
/// Every mode group's bit.
constexpr unsigned kAllModes = (1u << kModeGroupCount) - 1;

/// A group's id: "phone", "cw", "rtty", "psk", "js8" (in the scripts file and the settings).
std::string_view modeGroupId(ModeGroup g);
/// The group with this id; nullopt for none.
std::optional<ModeGroup> parseModeGroup(std::string_view id);
/// A group's title, in English for tr(): "Phone", "CW", "RTTY", "PSK", "JS8Call".
const char *modeGroupTitle(ModeGroup g);
/// RTTY, PSK and JS8Call: typed into a program, so a script can be copied there.
bool keyboard(ModeGroup g);
/// The group of a QSO's MODE and SUBMODE: SSB, AM, FM and DIGITALVOICE (or a USB or LSB submode) phone; CW; RTTY; JS8, and
/// MFSK's JS8, JS8Call; PSK and the other keyboard modes fldigi has (Olivia, Contestia, MFSK, Hell, MT63, Thor, Domino...)
/// PSK. nullopt for none, and for the WSJT-X modes (FT8, FT4, JT65, Q65...), whose programs make their own messages.
std::optional<ModeGroup> modeGroupOf(std::string_view mode, std::string_view submode);

/// A script: a built-in one, as you have it, or one of your own.
struct Script {
    std::string id;       ///< built-in "social.cw.answer"; yours "mine.1"...
    std::string title;    ///< a built-in's in English (translated where shown) until you change it
    unsigned activities = 0;  ///< adif::aids::kEveryday | kActivation | kHunting | kContest
    unsigned modes = 0;   ///< modeBit()s
    std::string text;     ///< with {VARIABLES}
    bool before = false;  ///< before a contact (calling CQ: no call yet), not during one
    bool shown = true;    ///< in Operating Aids
    bool builtIn = false;  ///< one of builtIns(), as you have it
    bool changed = false;  ///< a built-in whose title, text, activities or modes you changed
    bool words = false;    ///< a built-in's text in words (phone): translated where shown, until changed
};

/// The built-in scripts, in the order of a contact for each activity.
const std::vector<Script> &builtIns();
/// The built-in script with this id; nullptr when none has it.
const Script *findBuiltIn(std::string_view id);

/// The scripts as you have them, from the scripts file's text: the built-ins (as you changed or hid them; those you removed
/// left out), then yours, in the order you made them. One of yours for a contest is for an activation too: Activating, as the
/// script editor's tick says it.
std::vector<Script> load(std::string_view fileText);
/// The scripts file: a record for each built-in you changed, hid or removed, and one for each of yours.
std::string fileText(const std::vector<Script> &scripts, std::string_view programVersion, std::string_view utcTimestamp);
/// An id for a new script of your own ("mine.1", "mine.2"...): one no script has.
std::string newId(const std::vector<Script> &scripts);

/// The scripts Operating Aids shows for an activity (aids::activityBit), a mode group, and before a contact (no call yet) or
/// during one, in the order they are sent: the library's; during an activation's contact, its own (the report, your park, the
/// thanks) before those it shares with Everyday (your station, your weather), which a quick exchange leaves out.
std::vector<const Script *> applicable(const std::vector<Script> &scripts, unsigned activityBit, ModeGroup group, bool before);

/// The scripts of one exchange as steps, in their order, one of them open: the next to send. Copying a step opens the one
/// after it; any can be opened again. They start from the first at another exchange.
class Steps {
public:
    /// The scripts, by id, and the exchange they are for (`exchange`: the caller's words for the style, the mode, before or
    /// during a contact, and whose). In the same exchange the open step stays (or the one in its place, when it is hidden).
    void set(const std::vector<std::string> &ids, const std::string &exchange);
    /// How many steps there are.
    size_t count() const { return ids_.size(); }
    size_t open() const;  ///< the open step, from 0
    /// Whether this step was copied in this exchange.
    bool copied(size_t step) const { return step < ids_.size() && copied_.count(ids_[step]) > 0; }
    void choose(size_t step);  ///< open this one
    void copy(size_t step);    ///< this one was copied: the one after it opens; the last stays open
    /// The steps a block of `most` shows, in their order: the open one and those after it, then those before it (the last
    /// of them first) when it is near the end.
    std::vector<size_t> shown(size_t most) const;

private:
    std::vector<std::string> ids_;
    std::string exchange_, open_;
    size_t at_ = 0;  // the open step's place
    std::set<std::string> copied_;
};

/// A variable a script can use: its {NAME}, and what it is (English, for tr()).
struct Variable {
    const char *name, *what;
};
/// The variables a script can use, in the order the scripts' editor offers them (Insert Variable).
const std::vector<Variable> &variables();
/// Each variable's value, by name (without the braces).
using Values = std::map<std::string, std::string>;
/// The text with each {VARIABLE} that has a value written out. One without a value (or not a variable) stays as it is,
/// and is listed in *missing, once, in the order met.
std::string fill(std::string_view text, const Values &values, std::vector<std::string> *missing = nullptr);

/// A callsign in the ITU phonetic alphabet, letter by letter ("K1ABC": "Kilo 1 Alfa Bravo Charlie"); digits and '/' as
/// they are.
std::string phonetic(std::string_view call);

}  // namespace adif::scripts
