// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's workflows: History (the log, what it reached on each layer) and Live (the spots, and which of them to work), with
// Live's two presets, DX Chase and POTA. Each workflow keeps its own values of the keys it keeps, put back when it is chosen
// again. Its parts: the workflow in force, the keys each keeps and its first values, switchWorkflow, and the controls set from
// the settings (interface in MapInternal.h).
//
// Settings:  mapWorkflow, mapQuickView; each workflow's own values as mapWf<n><key>, and mapWf<n>Saved once it has some
//            (stored keys: never renamed).
// See:       docs/USER_GUIDE.md, "Interactive Map".
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"

#include <algorithm>
#include <map>

using namespace adifhost;

namespace map {

#pragma mark - The workflows

int workflow() { return settings::mapWorkflow.get(); }
bool live() { return workflow() >= 1; }  // Live, DX Chase or POTA: the spots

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

// What a workflow starts from the first time (the registry's kLiveFirst, kDxChaseFirst, kPotaFirst): a key's value, nullptr none.
template <size_t N>
const char *presetOf(const settings::Preset (&presets)[N], const std::string &key) {
    for (const settings::Preset &p : presets)
        if (key == p.setting->key) return p.value;
    return nullptr;
}

// Live, the first time: the spots, with their calls; the countries and parks you worked shaded; the grey line; the list of spots.
static std::string liveDefault(const std::string &key) {
    const char *v = presetOf(settings::kLiveFirst, key);
    return v ? v : "";
}

// A workflow's first time: History as the settings were; Live as above; DX Chase, Live for the DXCC entities and bands you need
// (Needed on its band, plain DX spots, none of your own country's stations, no parks, the grey line); POTA, Live for the parks (POTA
// activators, every park, no DXCC shading).
static std::string workflowDefault(const std::string &key, int wf) {
    if (wf <= 0) return "";
    if (wf >= 2)
        if (const char *v = wf == 2 ? presetOf(settings::kDxChaseFirst, key) : presetOf(settings::kPotaFirst, key)) return v;
    return liveDefault(key);
}

void syncControls();

// This workflow's values are kept under mapWf<n><key>; the other's come back, or its first time's (workflowDefault).
void switchWorkflow(int to) {
    int from = workflow();
    if (to == from) return;
    std::string fromWf = std::to_string(from), toWf = std::to_string(to);
    for (const std::string &k : workflowKeys()) settings::mapWf.setText(fromWf + k, settings::textNamed(k));
    settings::mapWfSaved.set(fromWf, true);
    bool saved = settings::mapWfSaved.get(toWf);
    for (const std::string &k : workflowKeys()) settings::setTextNamed(k, saved ? settings::mapWf.text(toWf + k) : workflowDefault(k, to));
    if (to == 3) settings::mapSpotsProgram.set("POTA");  // POTA's own, whatever Clear or a program menu left in its keeping
    settings::mapWorkflow.set(to);
    syncControls();
}

void workflowBars(int wf) {
    mw.dates.hidden = mw.confirmed.hidden = wf >= 1;  // the spots don't follow them (a tag says when they're on)
    mw.spotAgeBar.hidden = mw.spotSourceBar.hidden = mw.dxccBar.hidden = mw.potaBar.hidden = wf < 1;
}

void syncControls() {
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

}  // namespace map
