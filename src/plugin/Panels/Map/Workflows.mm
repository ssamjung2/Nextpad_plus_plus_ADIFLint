// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's workflows: History (the log, what it reached on each layer) and On the Air (the stations spotted now, and which of them
// to work). Each keeps its own values of the keys it keeps, in each of the Map's set-ups (Setups.mm), put back when it is chosen
// again. Its parts: the workflow in force, the keys each keeps and its first values, switchWorkflow, the controls set from the
// settings, and an earlier version's DX Chase and POTA read once into On the Air (interface in MapInternal.h).
//
// Settings:  mapWorkflow, mapQuickView; each workflow's own values as mapWf<n><key> (the Operating set-up's as
//            mapSetupOperatingWf<n><key>), and their Saved once kept; mapUserViews (stored keys: never renamed).
// See:       docs/USER_GUIDE.md, "Interactive Map".
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "adif_styles.h"

#include <algorithm>
#include <cstring>
#include <map>

using namespace adifhost;

namespace map {

#pragma mark - The workflows

int workflow() { return settings::mapWorkflow.get(); }
bool onAir() { return workflow() == 1; }  // the spots

int quickView() {
    return settings::mapQuickView.get();
}

// The declarations in kKeptByWorkflow (adif_settings.h): its contacts and lines, colours, list, Quick View, the sun's shading and
// the spots' program, then its layers' boxes, each part in the order declared. A saved view writes its values in this order, and
// mapUserViews' JSON shows it.
std::vector<std::string> workflowKeys() {
    auto box = [](const settings::Spec *s) {
        for (const MapLayerSpec &l : mapLayers())
            for (const settings::Flag *f : {l.showSetting, l.overlaySetting, l.labelsSetting})
                if (f && &f->spec == s) return true;
        return false;
    };
    std::vector<std::string> keys, boxes;
    for (const settings::Spec *s : settings::inGroup(settings::kKeptByWorkflow)) (box(s) ? boxes : keys).push_back(s->key);
    keys.insert(keys.end(), boxes.begin(), boxes.end());
    return keys;
}

// On the Air, the first time: the spots, with their calls; the countries and parks you worked shaded; the grey line; the list of
// spots (the registry's kOnAirFirst: a key kept by a workflow that isn't there starts empty). History starts as the settings were.
static std::string workflowDefault(const std::string &key, int wf) {
    if (wf <= 0) return "";
    for (const settings::Preset &p : settings::kOnAirFirst)
        if (key == p.setting->key) return p.value;
    return "";
}

void syncControls();

// This workflow's values are kept for the set-up in force (workflowKept); the other's come back, or its first time's
// (workflowDefault).
void switchWorkflow(int to) {
    int from = workflow();
    to = std::clamp(to, 0, 1);
    if (to == from) return;
    for (const std::string &k : workflowKeys()) keepForWorkflow(from, k, settings::textNamed(k));
    markWorkflowKept(from);
    bool saved = workflowKept(to);
    for (const std::string &k : workflowKeys()) settings::setTextNamed(k, saved ? keptForWorkflow(to, k) : workflowDefault(k, to));
    settings::mapWorkflow.set(to);
    syncControls();
}

void workflowBars(int wf) {
    mw.dates.hidden = mw.confirmed.hidden = wf >= 1;  // the spots don't follow them (a tag says when they're on)
    mw.spotAgeBar.hidden = mw.spotSourceBar.hidden = mw.dxccBar.hidden = mw.potaBar.hidden = wf < 1;
}

void syncControls() {
    if (!mw.host) return;  // not made yet: it reads the settings as it is
    ADIFMapLook saved = savedLook();
    auto state = [](bool on) { return on ? NSControlStateValueOn : NSControlStateValueOff; };
    for (const MapLayerSpec &l : mapLayers()) {
        if (mw.show[l.id]) mw.show[l.id].state = state(saved[l.id].show);
        mw.overlay[l.id].state = state(saved[l.id].overlay);  // none (the contact in hand's): nothing set
        mw.labels[l.id].state = state(saved[l.id].labels);
    }
    labelsFollow();
    mw.contacts.state = state(settings::mapContacts.get());
    mw.lines.state = state(settings::mapPaths.get());
    mw.mine.state = state(settings::mapMine.get());
    [mw.colorBy selectItemAtIndex:settings::mapColorBy.get()];
    mw.listKind.selectedSegment = settings::mapListKind.get();
    int wf = workflow();
    mw.workflow.selectedSegment = wf;
    mw.spotsSection.hidden = wf < 1;
    workflowBars(wf);

    mw.spotLens = wf >= 1 ? lensOfView(quickView()) : 0;
    applyViewFilters();
    refresh();       // the data and the look, the Quick Views' counts
    refreshSpots();  // the feeds start or stop with the Spots layer
}

#pragma mark - DX Chase and POTA, read once

namespace {

// An earlier version's workflows 2 and 3, each On the Air with values of its own: their names, the Quick View each opened on (Needed
// on its band, POTA activators), and what each kept to itself (plain DX spots and only DX; POTA's spots only).
constexpr int kDxChase = 2, kPota = 3;
const char *const kOldNames[] = {"", "", N_("DX Chase"), N_("POTA")};
const int kOldFirstView[] = {0, 0, 1, 6};

// One of yours, named for the workflow, from its values (`value` reads a key it kept): the keys a workflow keeps and which spots
// show, as Save View… keeps them; what the workflow kept to itself said outright, as it no longer is.
NSDictionary *viewOf(int wf, const std::function<std::string(const std::string &key)> &value) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (const std::string &k : workflowKeys())
        if (k != settings::mapQuickView.key()) values[ADIFString(k)] = ADIFString(value(k));
    if (wf == kDxChase && value(settings::mapSpotsDxOnly.key()).empty()) values[ADIFString(settings::mapSpotsDxOnly.key())] = @"1";
    if (wf == kPota) values[ADIFString(settings::mapSpotsProgram.key())] = @"POTA";
    int lens = std::atoi(value(settings::mapQuickView.key()).c_str());
    if (value(settings::mapQuickView.key()).empty() || lens < 0 || (size_t)lens >= kOnAirViewCount) lens = kOldFirstView[wf];
    return @{
        @"name" : T(ADIFString(kOldNames[wf])), @"wf" : @1, @"lens" : @(lens), @"values" : values, @"band" : @"", @"mode" : @"",
        @"dates" : @0, @"year" : @"", @"confirmed" : @0
    };
}

}  // namespace

// The World Map's keys hold an earlier version's set-up (no other set-up was kept then): DX Chase or POTA in force becomes On the
// Air on its Quick View, and the values of each, in force or kept, a Quick View of yours named for it; your Quick Views saved in
// either are listed with On the Air's, after those it had; a style's saved values that chose either choose On the Air. Each step
// leaves nothing to do again, so it is safe at each start.
void mergeOldWorkflows() {
    std::vector<NSDictionary *> views;
    const int inForce = std::atoi(settings::textOf(settings::mapWorkflow.spec).c_str());
    if (inForce == kDxChase || inForce == kPota) {
        views.push_back(viewOf(inForce, [](const std::string &k) { return settings::textNamed(k); }));
        settings::mapWfSaved.clear(std::to_string(inForce));  // its values in force are newer than those it kept
    }
    for (int wf : {kDxChase, kPota}) {
        std::string n = std::to_string(wf);
        if (!settings::mapWfSaved.get(n)) continue;
        views.push_back(viewOf(wf, [&](const std::string &k) { return settings::mapWf.text(n + k); }));
        settings::mapWfSaved.clear(n);
    }
    NSMutableArray *kept = [NSMutableArray array], *moved = [NSMutableArray array];
    for (NSDictionary *v in userViews()) {
        int wf = [v[@"wf"] respondsToSelector:@selector(intValue)] ? [v[@"wf"] intValue] : 0;
        if (wf != kDxChase && wf != kPota) {
            [kept addObject:v];
            continue;
        }
        NSMutableDictionary *m = [v mutableCopy];
        m[@"wf"] = @1;
        [moved addObject:m];
    }
    if (moved.count || !views.empty()) {
        [kept addObjectsFromArray:moved];
        for (NSDictionary *v : views) [kept addObject:v];
        saveUserViews(kept);
    }
    if (inForce == kDxChase || inForce == kPota) {  // On the Air, as it was kept, on the Quick View the workflow opened on
        bool saved = settings::mapWfSaved.get("1");
        for (const std::string &k : workflowKeys())
            settings::setTextNamed(k, saved ? settings::mapWf.text("1" + k) : workflowDefault(k, 1));
        settings::mapQuickView.set(kOldFirstView[inForce]);
        settings::mapWorkflow.set(1);
    }
    // A style's saved values and your own defaults for it, where they chose DX Chase or POTA.
    for (int i = 0; i < styles::kStyleCount; ++i) {
        auto s = (styles::OperatingStyle)i;
        for (const std::string &key : {styles::savedKey(s, settings::mapWorkflow.key()), styles::mineKey(s, settings::mapWorkflow.key())}) {
            int wf = std::atoi(settings::textNamed(key).c_str());
            if (wf != kDxChase && wf != kPota) continue;
            settings::setTextNamed(key, "1");
            std::string base = key.substr(0, key.size() - std::strlen(settings::mapWorkflow.key()));
            if (wf == kDxChase && settings::textNamed(base + settings::mapSpotsDxOnly.key()).empty())
                settings::setTextNamed(base + settings::mapSpotsDxOnly.key(), "1");
            if (wf == kPota) settings::setTextNamed(base + settings::mapSpotsProgram.key(), "POTA");
        }
    }
}

}  // namespace map
