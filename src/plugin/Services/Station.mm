// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Station profiles and the running activation: see Station.h. Its parts: the profiles file, the running activation, the
// profiles, the active profile and the station fields, and the progress of the running activation.
#import "Services/Station.h"
#import "Foundation/L10n.h"

#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include "adif_programs.h"

#include <sys/stat.h>

using namespace adifhost;

namespace station {
namespace {

#pragma mark - The profiles file

std::string profilesPath() {
    std::string dir = configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-profiles.adi";
}

struct Cache {
    std::vector<adif::StationProfile> list;
    time_t mtime = -1;
    off_t size = -1;
} cache;

bool save(const std::vector<adif::StationProfile> &list) {
    std::string path = profilesPath();
    if (path.empty()) return false;
    std::string text = adif::profilesText(list, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
    NSData *data = [NSData dataWithBytes:text.data() length:text.size()];
    if (![data writeToFile:ADIFString(path) options:NSDataWritingAtomic error:nil]) return false;
    cache.list = list;
    struct stat st{};
    if (stat(path.c_str(), &st) == 0) cache.mtime = st.st_mtime, cache.size = st.st_size;
    return true;
}

}  // namespace

#pragma mark - The running activation

// Kept in ADIFLint.ini so it survives a restart.

Activation activation() {
    Activation a;
    a.active = settings::activationActive.get();
    std::string p = settings::activationProgram.get();
    a.program = p == "WWFF" ? adif::Program::WWFF : p == "SOTA" ? adif::Program::SOTA : adif::Program::POTA;
    std::vector<std::string> bad;
    std::string why;
    a.refs = adif::parseReferences(a.program, settings::activationRefs.get(), &bad, &why);
    if (a.refs.empty()) a.active = false;
    return a;
}

#pragma mark - The profiles

// Cached: read again only when the file's modification time or size differs from what was read or written last.
std::vector<adif::StationProfile> profiles() {
    std::string path = profilesPath();
    struct stat st{};
    if (path.empty() || stat(path.c_str(), &st) != 0) {
        cache = Cache{};
        return {};
    }
    if (st.st_mtime != cache.mtime || st.st_size != cache.size) {
        NSData *data = [NSData dataWithContentsOfFile:ADIFString(path)];
        std::string text = data ? std::string((const char *)data.bytes, data.length) : std::string();
        cache.list = adif::parseProfiles(text);
        cache.mtime = st.st_mtime;
        cache.size = st.st_size;
    }
    return cache.list;
}

bool saveProfiles(const std::vector<adif::StationProfile> &list) {
    if (!save(list)) return false;
    stationChanged();
    scriptsChanged();
    return true;
}

std::string profilesFile() { return profilesPath(); }

void cmdStationProfiles() { openProfiles(std::string(), false); }

void cmdStationFacts() {
    std::vector<adif::StationProfile> list = profiles();
    NSInteger chosen = chosenProfile();
    std::string name = chosen > 0 && (size_t)chosen <= list.size() ? list[(size_t)chosen - 1].name : list.empty() ? std::string() : list[0].name;
    openProfiles(name, true);
}

bool profileForCall(const std::string &call, adif::StationProfile *out) {
    std::vector<adif::StationProfile> list = profiles();
    NSInteger chosen = chosenProfile();
    if (chosen > 0 && (size_t)chosen <= list.size()) {
        const adif::StationProfile &p = list[(size_t)chosen - 1];
        if (call.empty() || adif::equalsNoCase(p.get("STATION_CALLSIGN"), call)) return *out = p, true;
    }
    if (call.empty()) return false;
    for (const adif::StationProfile &p : list)
        if (adif::equalsNoCase(p.get("STATION_CALLSIGN"), call)) return *out = p, true;
    return false;
}

#pragma mark - The active profile and the station fields

NSInteger chosenProfile() {
    std::string name = settings::qsoProfile.get();
    if (name.empty()) return 0;
    std::vector<adif::StationProfile> list = profiles();
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return (NSInteger)i + 1;
    return 0;
}

void chooseProfile(NSInteger index) {
    settings::Batch chosen;  // told once the station follows
    std::vector<adif::StationProfile> list = profiles();
    settings::qsoProfile.set(index >= 1 && (size_t)index <= list.size() ? list[(size_t)index - 1].name : std::string());
    stationChanged();
}

std::string defaultProfile() { return settings::profileDefault.get(); }

void setDefaultProfile(const std::string &name) { settings::profileDefault.set(name); }

void applyDefaultProfile() {
    std::string name = defaultProfile();
    if (name.empty()) return;
    std::vector<adif::StationProfile> list = profiles();
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return chooseProfile((NSInteger)i + 1);
}

adif::FieldList stationFields() {
    adif::FieldList out;
    NSInteger i = chosenProfile();
    std::vector<adif::StationProfile> list = profiles();
    if (i >= 1 && (size_t)i <= list.size()) out = list[(size_t)i - 1].fields;
    Activation a = activation();
    if (a.active) out = adif::overlay(out, adif::activationFields(a.program, a.refs));
    return out;
}

std::string stationLabel() {
    std::string out;
    NSInteger i = chosenProfile();
    std::vector<adif::StationProfile> list = profiles();
    if (i >= 1 && (size_t)i <= list.size()) out = trf("profile {name}", {{"name", list[(size_t)i - 1].name}});
    Activation a = activation();
    if (a.active) out += (out.empty() ? "" : ", ") + trf("activating {refs}", {{"refs", ADIFJoined(a.refs, ", ")}});
    return out;
}

#pragma mark - Progress of the running activation

std::vector<ActivationProgress> activationCounts(std::string_view text, const adif::DocModel &m) {
    Activation a = activation();
    std::vector<ActivationProgress> out;
    if (!a.active) return out;
    std::string today = utcNow("%Y%m%d");
    for (const adif::Activation &act : adif::programActivations(text, m, a.program, settings::stationCall.get())) {
        if (std::find(a.refs.begin(), a.refs.end(), act.park) == a.refs.end()) continue;
        if (a.program != adif::Program::WWFF && act.date != today) continue;
        bool sota = a.program == adif::Program::SOTA, pota = a.program == adif::Program::POTA;
        adif::i18n::Args args = {{"park", act.park}, {"n", std::to_string(act.qsos)}, {"needed", std::to_string(act.needed)}};
        std::string line =
            act.activated() ? trf(pota ? "{park} today: {n}, activated" : sota ? "{park}: {n} stations, activated" : "{park}: {n}, activated", args)
                            : trf(pota ? "{park} today: {n} of {needed}" : sota ? "{park}: {n} of {needed} stations" : "{park}: {n} of {needed}",
                                  args);
        out.push_back({line, act.qsos, act.needed});
    }
    if (out.empty()) out.push_back({trf("{refs}: no QSOs yet", {{"refs", ADIFJoined(a.refs, ", ")}}), 0, 0});
    return out;
}

std::string activationProgress(std::string_view text, const adif::DocModel &m) {
    std::string out;
    for (const ActivationProgress &p : activationCounts(text, m)) out += (out.empty() ? "" : "  ·  ") + p.text;
    return out;
}

}  // namespace station
