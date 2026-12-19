// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Styles (docs/OPERATING_STYLES_PLAN.md): Social, Chasing, Contest and Portable, each a set of the Map's own
// settings for what the operator is doing. A style owns only `map*` keys; it never changes Offline Mode, accounts, the
// logging target, a contest or the log. Each has three layers: its starting point (the recommended defaults, or the
// operator's own once saved), the operator's changes (saved when the style is left, back when it is chosen again), and
// what is on screen. Choosing a style is a Transition: every key it changes, before and after, so it can be reported
// ("What changed?") and undone ("Restore previous layout"). The Map applies it (OperatingStyles.mm).
//
// Settings:  mapStyle (adif_settings.h): mapStyle<Id><key> and mapStyle<Id>Saved, a style's saved state;
//            mapStyle<Id>Mine<key> and mapStyle<Id>Mine, the operator's own defaults (<Id>: Social, Chasing, Contest...)
#pragma once

#include <functional>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::styles {

/// An operating style.
enum class OperatingStyle { Social, Chasing, Contest, Portable };
/// How many styles there are.
constexpr int kStyleCount = 4;

/// A style's stored id: "social", "chasing", "contest", "portable".
std::string_view id(OperatingStyle s);
/// The style a stored id names; nullopt: none chosen (empty or unknown).
std::optional<OperatingStyle> parse(std::string_view id);
/// A style's name in English, for tr(): "Social"...
const char *title(OperatingStyle s);

/// Settings by key.
using Settings = std::map<std::string, std::string>;
/// Reads a setting by key.
using Getter = std::function<std::string(const std::string &key)>;
/// Writes a setting by key.
using Setter = std::function<void(const std::string &key, const std::string &value)>;

// MARK: - A style's keys and saved state

/// The settings a style sets the first time (and on Reset); only `map*` keys.
const Settings &defaults(OperatingStyle s);
/// The keys a style keeps for itself, in key order: those the settings registry says a workflow or a style keeps
/// (adif_settings.h, kKeptByWorkflow and kKeptByStyle: a workflow's own, and every key any style's defaults name).
std::vector<std::string> ownedKeys();

/// Where a style's saved state lives in the settings: "mapStyle" + Id + key (as the Map's workflows keep theirs,
/// "mapWf" + N + key), and "mapStyle" + Id + "Saved" once saved.
std::string savedKey(OperatingStyle s, std::string_view key);
/// Whether the style has saved state.
bool hasSaved(OperatingStyle s, const Getter &get);
/// Keeps the owned keys' values as the style's saved state.
void save(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get, const Setter &set);
/// Forgets the operator's changes to a style (Reset).
void forget(OperatingStyle s, const std::vector<std::string> &owned, const Setter &set);

// MARK: - The operator's own defaults

/// Where the operator's own defaults for a style (Save) live: what it starts from, and what Reset gives back, in place of
/// the recommended ones. Kept as "mapStyle" + Id + "Mine" + key, and "mapStyle" + Id + "Mine" once saved.
std::string mineKey(OperatingStyle s, std::string_view key);
/// Whether the operator saved their own defaults for the style.
bool hasMine(OperatingStyle s, const Getter &get);
/// Keeps the owned keys' values as the operator's own defaults.
void saveMine(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get, const Setter &set);
/// Forgets the operator's own defaults: the recommended ones apply again.
void forgetMine(OperatingStyle s, const std::vector<std::string> &owned, const Setter &set);
/// A style's starting point: the operator's own defaults when saved, else the recommended.
Settings startingPoint(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get);

// MARK: - Choosing a style

/// What choosing a style sets: its saved state when it has one, else its starting point. Owned keys neither names are
/// left as they are.
Settings target(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get);

/// The owned keys' values as they are: before and after a change of style, for its report.
Settings snapshot(const std::vector<std::string> &owned, const Getter &get);

/// One key a change of style changed.
struct Change {
    std::string key, before, after;
};
/// A change of style: from one (or none) to another (or none), and what it changed.
struct Transition {
    std::optional<OperatingStyle> from, to;
    std::vector<Change> changes;  ///< only the keys whose value changed, in key order
};
/// The keys that differ between two snapshots (a key missing from one counts as empty).
Transition diff(std::optional<OperatingStyle> from, std::optional<OperatingStyle> to, const Settings &before, const Settings &after);
/// The same transition backwards: Restore previous layout.
Transition reversed(const Transition &t);

/// Whether the settings differ from the style's starting point (the changed mark): with the operator's own defaults, any
/// owned key (when `owned` is given); else a recommended key.
bool customized(OperatingStyle s, const Getter &get, const std::vector<std::string> &owned = {});

}  // namespace adif::styles
