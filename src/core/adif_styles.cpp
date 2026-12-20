// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Styles: see adif_styles.h. Its parts: the styles (their defaults from the settings registry), their keys, saved
// state and the operator's own defaults, and the transitions.
#include "adif_styles.h"

#include "adif_i18n.h"
#include "adif_settings.h"

#include <algorithm>
#include <array>
#include <set>

namespace adif::styles {

// MARK: - The styles

namespace {

struct Style {
    OperatingStyle style;
    const char *id, *title, *savedId;
};
const std::array<Style, kStyleCount> kStyles = {{
    {OperatingStyle::Social, "social", N_("Social"), "Social"},
    {OperatingStyle::Chasing, "chasing", N_("Chasing"), "Chasing"},
    {OperatingStyle::Contest, "contest", N_("Contest"), "Contest"},
    {OperatingStyle::Portable, "portable", N_("Portable"), "Portable"},
}};

const Style &find(OperatingStyle s) { return kStyles[(size_t)s]; }

// Each style's defaults, as the settings registry declares them (adif_settings.h, kSocialDefaults ...).
template <size_t N>
Settings from(const settings::Preset (&presets)[N]) {
    Settings out;
    for (const settings::Preset &p : presets) out[p.setting->key] = p.value;
    return out;
}
const Settings kSocial = from(settings::kSocialDefaults);
const Settings kChasing = from(settings::kChasingDefaults);
const Settings kContest = from(settings::kContestDefaults);
const Settings kPortable = from(settings::kPortableDefaults);

}  // namespace

std::string_view id(OperatingStyle s) { return find(s).id; }

std::optional<OperatingStyle> parse(std::string_view id) {
    for (const Style &s : kStyles)
        if (id == s.id) return s.style;
    return std::nullopt;
}

const char *title(OperatingStyle s) { return find(s).title; }

// MARK: - Keys, saved state and the operator's own defaults

const Settings &defaults(OperatingStyle s) {
    switch (s) {
        case OperatingStyle::Social: return kSocial;
        case OperatingStyle::Chasing: return kChasing;
        case OperatingStyle::Contest: return kContest;
        case OperatingStyle::Portable: break;
    }
    return kPortable;
}

std::vector<std::string> ownedKeys() {
    std::set<std::string> keys;
    for (const settings::Spec *s : settings::inGroup(settings::kKeptByWorkflow | settings::kKeptByStyle)) keys.insert(s->key);
    return {keys.begin(), keys.end()};
}

std::string savedKey(OperatingStyle s, std::string_view key) { return settings::mapStyle.key() + std::string(find(s).savedId) + std::string(key); }

bool hasSaved(OperatingStyle s, const Getter &get) { return get(savedKey(s, "Saved")) == "1"; }

void save(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get, const Setter &set) {
    for (const std::string &k : owned) set(savedKey(s, k), get(k));
    set(savedKey(s, "Saved"), "1");
}

void forget(OperatingStyle s, const std::vector<std::string> &owned, const Setter &set) {
    for (const std::string &k : owned) set(savedKey(s, k), "");
    set(savedKey(s, "Saved"), "");
}

std::string mineKey(OperatingStyle s, std::string_view key) { return savedKey(s, "Mine") + std::string(key); }

bool hasMine(OperatingStyle s, const Getter &get) { return get(mineKey(s, "")) == "1"; }

void saveMine(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get, const Setter &set) {
    for (const std::string &k : owned) set(mineKey(s, k), get(k));
    set(mineKey(s, ""), "1");
}

void forgetMine(OperatingStyle s, const std::vector<std::string> &owned, const Setter &set) {
    for (const std::string &k : owned) set(mineKey(s, k), "");
    set(mineKey(s, ""), "");
}

Settings startingPoint(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get) {
    if (!hasMine(s, get)) return defaults(s);
    Settings out;
    for (const std::string &k : owned) out[k] = get(mineKey(s, k));
    return out;
}

// MARK: - Transitions

Settings target(OperatingStyle s, const std::vector<std::string> &owned, const Getter &get) {
    if (!hasSaved(s, get)) return startingPoint(s, owned, get);
    Settings out;
    for (const std::string &k : owned) out[k] = get(savedKey(s, k));
    return out;
}

Settings snapshot(const std::vector<std::string> &owned, const Getter &get) {
    Settings out;
    for (const std::string &k : owned) out[k] = get(k);
    return out;
}

Transition diff(std::optional<OperatingStyle> from, std::optional<OperatingStyle> to, const Settings &before, const Settings &after) {
    Transition t{from, to, {}};
    std::set<std::string> keys;
    for (const auto &kv : before) keys.insert(kv.first);
    for (const auto &kv : after) keys.insert(kv.first);
    auto value = [](const Settings &m, const std::string &k) {
        auto it = m.find(k);
        return it == m.end() ? std::string() : it->second;
    };
    for (const std::string &k : keys)
        if (value(before, k) != value(after, k)) t.changes.push_back({k, value(before, k), value(after, k)});
    return t;
}

Transition reversed(const Transition &t) {
    Transition r{t.to, t.from, {}};
    for (const Change &c : t.changes) r.changes.push_back({c.key, c.after, c.before});
    return r;
}

bool customized(OperatingStyle s, const Getter &get, const std::vector<std::string> &owned) {
    if (hasMine(s, get) && !owned.empty())
        return std::any_of(owned.begin(), owned.end(), [&](const std::string &k) { return get(k) != get(mineKey(s, k)); });
    const Settings &d = defaults(s);
    return std::any_of(d.begin(), d.end(), [&](const auto &kv) { return get(kv.first) != kv.second; });
}

}  // namespace adif::styles
