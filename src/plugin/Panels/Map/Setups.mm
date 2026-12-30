// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's two set-ups: the World Map view's, for exploring, and the Operating view's, for operating. Each is its own values of the
// keys a set-up keeps (settings::setupKeys: its workflow, Quick View, layers, colours, the list, the sun's shading, the spots'
// program), and each workflow's own within it; the map's place and zoom are shared, so the map doesn't jump. The keys hold
// the one in force; the other is kept apart. The one window's view chooses: the World Map view's, or the Operating view's; in a
// window of its own the Map keeps the set-up of the view it left. Its parts: the set-up in force, each workflow's own in it, what is
// chosen kept across a change, the controls following it, and a change of set-up (interface in MapInternal.h).
//
// Settings:  mapSetupInForce; mapSetup<set-up><key> and mapSetup<set-up>Saved, the set-up not in force; the Operating set-up's
//            workflows' own as mapSetupOperatingWf<n><key> (the World Map's in mapWf) (stored keys: never renamed).
// See:       docs/reference/views-and-layouts.md, "The views".
#import "Panels/Map/MapInternal.h"
#import "Foundation/MainThread.h"
#import "Foundation/Observe.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#include "adif_layout.h"

using namespace adifhost;

namespace map {
namespace {

// A set-up's name in its keys ("mapSetupOperatingmapShowSpots"), and the Operating set-up's workflow's ("mapSetupOperatingWf1...").
const char *nameOf(Setup s) { return s == Setup::WorldMap ? "WorldMap" : "Operating"; }
std::string operatingWf(int wf) { return std::string(nameOf(Setup::Operating)) + "Wf" + std::to_string(wf); }

}  // namespace

#pragma mark - The set-up in force

Setup setupInForce() { return settings::mapSetupInForce.get() == 1 ? Setup::Operating : Setup::WorldMap; }

std::string operatingValue(const std::string &key) {
    const std::string name = nameOf(Setup::Operating);
    // In force, or not set up yet (then as now).
    if (setupInForce() == Setup::Operating || !settings::mapSetupSaved.get(name)) return settings::textNamed(key);
    return settings::mapSetup.text(name + key);
}

#pragma mark - Each workflow's own

// The World Map's as an earlier version kept them all (mapWf<n><key>); the Operating view's apart.
std::string keptForWorkflow(int wf, const std::string &key) {
    return setupInForce() == Setup::WorldMap ? settings::mapWf.text(std::to_string(wf) + key)
                                             : settings::mapSetup.text(operatingWf(wf) + key);
}

void keepForWorkflow(int wf, const std::string &key, const std::string &value) {
    if (setupInForce() == Setup::WorldMap) settings::mapWf.setText(std::to_string(wf) + key, value);
    else settings::mapSetup.setText(operatingWf(wf) + key, value);
}

bool workflowKept(int wf) {
    return setupInForce() == Setup::WorldMap ? settings::mapWfSaved.get(std::to_string(wf)) : settings::mapSetupSaved.get(operatingWf(wf));
}

void markWorkflowKept(int wf) {
    if (setupInForce() == Setup::WorldMap) settings::mapWfSaved.set(std::to_string(wf), true);
    else settings::mapSetupSaved.set(operatingWf(wf), true);
}

#pragma mark - What is chosen, kept across a change

// What is chosen on the map, kept across a change of set-up, which makes the map's data afresh: the thing itself (a square,
// an entity, a park, a contact's place, a station on a band), found again in the new data. The other kinds' indexes don't depend on
// the log (beacons, IOTA groups, POTA's parks, areas) and stay as they are.
ChosenThing chosenThing() {
    ChosenThing c{mw.view.selectedHit, "", 0, 0};
    const ADIFMapHit &h = c.hit;
    if (h.kind == ADIFMapHit::Square && h.index < mw.data.squares.size()) c.key = mw.data.squares[h.index].grid;
    else if (h.kind == ADIFMapHit::Dxcc && h.index < mw.dxcc.size()) c.key = std::to_string(mw.dxcc[h.index].dxcc);
    else if (h.kind == ADIFMapHit::Park && h.index < mw.data.parks.size())
        c.key = mw.data.parks[h.index].program + " " + mw.data.parks[h.index].reference;
    else if (h.kind == ADIFMapHit::Contact && h.index < mw.view.contacts.size())
        c.lat = mw.view.contacts[h.index].lat, c.lon = mw.view.contacts[h.index].lon;
    else if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size())
        c.key = mw.view.spots[h.index].spot.activator + " " + mw.view.spots[h.index].spot.band;
    return c;
}
void chooseAgain(const ChosenThing &c) {
    ADIFMapHit h = c.hit;
    auto find = [&](size_t n, auto same) {
        for (size_t i = 0; i < n; ++i)
            if (same(i)) return h.index = i, true;
        return false;
    };
    bool found = true;
    switch (h.kind) {
        case ADIFMapHit::None:
        case ADIFMapHit::Empty:
        case ADIFMapHit::Spotter: return;  // nothing, or a spotter (its index follows the spots)
        case ADIFMapHit::Square: found = find(mw.data.squares.size(), [&](size_t i) { return mw.data.squares[i].grid == c.key; }); break;
        case ADIFMapHit::Dxcc: found = find(mw.dxcc.size(), [&](size_t i) { return std::to_string(mw.dxcc[i].dxcc) == c.key; }); break;
        case ADIFMapHit::Park:
            found = find(mw.data.parks.size(),
                         [&](size_t i) { return mw.data.parks[i].program + " " + mw.data.parks[i].reference == c.key; });
            break;
        case ADIFMapHit::Contact:
            found = find(mw.view.contacts.size(),
                         [&](size_t i) { return mw.view.contacts[i].lat == c.lat && mw.view.contacts[i].lon == c.lon; });
            break;
        case ADIFMapHit::Spot:
            found = find(mw.view.spots.size(),
                         [&](size_t i) { return mw.view.spots[i].spot.activator + " " + mw.view.spots[i].spot.band == c.key; });
            break;
        default: break;
    }
    if (!found) return;
    const bool was = mw.choosingFromList;
    mw.choosingFromList = true;  // not a click: the list stays as it is
    [mw.view selectHit:h];
    mw.choosingFromList = was;
}

#pragma mark - The controls

void controlsFollow() {
    if (!mw.host) return;  // not made yet: it reads the settings as it is
    syncControls();
    applyLook();
    fillLook();
    fillPrograms();
}

#pragma mark - A change of set-up

// The set-up in force kept apart, the other's values back. The Operating set-up's first time is the World Map's as it is (the one
// set-up an earlier version kept), each workflow's own too. What is chosen on the map stays chosen when it is still there.
void useSetup(Setup to) {
    ADIF_ASSERT_MAIN("the Map's set-up changed");
    const Setup from = setupInForce();
    if (to == from) return;
    ChosenThing chosen = chosenThing();
    {
        settings::Batch changed;  // told once
        const std::vector<std::string> keys = settings::setupKeys();
        const std::string leaving = nameOf(from), coming = nameOf(to);
        for (const std::string &k : keys) settings::mapSetup.setText(leaving + k, settings::textNamed(k));
        settings::mapSetupSaved.set(leaving, true);
        if (settings::mapSetupSaved.get(coming)) {
            for (const std::string &k : keys) settings::setTextNamed(k, settings::mapSetup.text(coming + k));
        } else if (to == Setup::Operating) {
            for (int wf : {0, 1}) {
                const std::string n = std::to_string(wf);
                if (!settings::mapWfSaved.get(n)) continue;
                for (const std::string &k : workflowKeys()) settings::mapSetup.setText(operatingWf(wf) + k, settings::mapWf.text(n + k));
                settings::mapSetupSaved.set(operatingWf(wf), true);
            }
        }
        settings::mapSetupInForce.set(to == Setup::Operating ? 1 : 0);
        controlsFollow();
    }
    chooseAgain(chosen);
}

// The one window went to a view, or the Map moved: the World Map view's set-up there, the Operating view's there. A Map in a window
// of its own keeps the one in force, the view's it left: opened apart from the one window (Open in New Window), or shown there while
// the one window went to a view. The Logbook and Activation views hold no Map, and change nothing.
void followView() {
    if (!console::active() || console::apart(adif::layout::kMap)) return;
    if (mw.host.place == ADIFPanelPlaceWindow && mw.host.shown) return;
    switch (console::view()) {
        case adif::layout::View::WorldMap: return useSetup(Setup::WorldMap);
        case adif::layout::View::Operating: return useSetup(Setup::Operating);
        case adif::layout::View::Logbook:
        case adif::layout::View::Activation: return;
    }
}

void prepare() {
    mergeOldWorkflows();
    ui::observe(ADIFViewChangedNotification, nil, nil, ^(NSNotification *) { followView(); });
}

}  // namespace map
