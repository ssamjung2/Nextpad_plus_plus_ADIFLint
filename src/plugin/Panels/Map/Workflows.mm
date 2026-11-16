// The Map's workflows: History (the log) and Live (the spots), with Live's presets DX Chase and POTA.
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"

#include <algorithm>
#include <map>

using namespace adifhost;

namespace worldmap {

// ── The workflows: History (the log, what it reached on each layer) and Live (the spots, and
// which of them to work), with Live's two presets, DX Chase and POTA ──

int workflow() { return number("mapWorkflow", 0, 3); }
bool live() { return workflow() >= 1; }  // Live, DX Chase or POTA: the spots

// The Quick View chosen; -1 when the layers were changed since (History).
int quickView() {
    std::string v = setting("mapQuickView");
    return v.empty() ? 0 : std::clamp(std::atoi(v.c_str()), -1, 99);
}

// What each workflow keeps for itself: its layers, contacts and lines, colours, list, Quick
// View, and the sun's shading.
std::vector<std::string> workflowKeys() {
    std::vector<std::string> keys = {"mapContacts", "mapPaths", "mapMine", "mapColorBy", "mapListKind", "mapQuickView", "mapGreyLine", "mapDayNight",
                                     "mapSpotsProgram", "mapSpotsDxOnly"};
    for (const LayerUi &l : kLayerUi) {
        if (l.showKey) keys.push_back(l.showKey);
        keys.push_back(l.overlayKey);
        keys.push_back(l.labelsKey);
    }
    return keys;
}

// Live, the first time: the spots, with their calls; the countries and parks you worked shaded;
// the grey line; the list of spots.
std::string liveDefault(const std::string &key) {
    static const std::map<std::string, std::string> kLive = {
        {"mapShowSpots", "1"},    {"mapSpotLines", "0"},  {"mapSpotLabels", "1"}, {"mapSquares", "0"},  {"mapGrid", "0"},       {"mapLabels", "0"},
        {"mapDxcc", "1"},         {"mapCountries", "0"},  {"mapShowPota", "1"},   {"mapPota", "0"},     {"mapShowStates", "0"}, {"mapUsStates", "0"},
        {"mapShowCounties", "0"}, {"mapCounties", "0"},   {"mapShowCq", "0"},     {"mapCqZones", "0"},  {"mapShowItu", "0"},    {"mapItuZones", "0"},
        {"mapShowIota", "0"},     {"mapIota", "0"},       {"mapCities", "0"},     {"mapContacts", "0"}, {"mapPaths", "0"},      {"mapMine", "1"},
        {"mapColorBy", "0"},      {"mapListKind", "3"},   {"mapQuickView", "0"},  {"mapGreyLine", "1"}, {"mapDayNight", "0"}};
    auto it = kLive.find(key);
    return it == kLive.end() ? "" : it->second;
}

// A workflow's first time: History as the settings were; Live as above; DX Chase, Live for the
// DXCC entities and bands you need (Needed on its band, plain DX spots, none of your own
// country's stations, no parks, the grey line);
// POTA, Live for the parks (POTA activators, every park, no DXCC shading).
std::string workflowDefault(const std::string &key, int wf) {
    static const std::map<std::string, std::string> kDxChase = {{"mapQuickView", "1"}, {"mapShowPota", "0"}, {"mapSpotsProgram", "-"}, {"mapSpotsDxOnly", "1"}};
    static const std::map<std::string, std::string> kPota = {{"mapQuickView", "6"}, {"mapShowPota", "1"}, {"mapPota", "1"}, {"mapPotaLabels", "1"},
                                                             {"mapDxcc", "0"},       {"mapGreyLine", "0"}, {"mapSpotsProgram", "POTA"}};
    if (wf <= 0) return "";
    if (wf >= 2)
        if (auto it = (wf == 2 ? kDxChase : kPota).find(key); it != (wf == 2 ? kDxChase : kPota).end()) return it->second;
    return liveDefault(key);
}

void syncControls();

// To the other workflow: this one's settings kept, the other's back (Live's first time, its own).
void switchWorkflow(int to) {
    int from = workflow();
    if (to == from) return;
    std::string fromKey = "mapWf" + std::to_string(from), toKey = "mapWf" + std::to_string(to);
    for (const std::string &k : workflowKeys()) setSetting((fromKey + k).c_str(), setting(k.c_str()));
    setSetting((fromKey + "Saved").c_str(), "1");
    bool saved = setting((toKey + "Saved").c_str()) == "1";
    for (const std::string &k : workflowKeys()) setSetting(k.c_str(), saved ? setting((toKey + k).c_str()) : workflowDefault(k, to));
    if (to == 3) setSetting("mapSpotsProgram", "POTA");  // POTA's own, whatever Clear or a program menu left in its keeping
    setSetting("mapWorkflow", std::to_string(to));
    syncControls();
}

// The controls as the settings now say (a workflow or a Quick View set them), then the map.
// The toolbar's menus for a workflow: History's dates and confirmation, Live's spot age, sources,
// DXCC and program.
void workflowBars(int wf) {
    mw.dates.hidden = mw.confirmed.hidden = wf >= 1;  // the spots don't follow them (a tag says when they're on)
    mw.spotAgeBar.hidden = mw.spotSourceBar.hidden = mw.dxccBar.hidden = mw.potaBar.hidden = wf < 1;
}

void syncControls() {
    ADIFMapStyle saved = savedStyle();
    auto state = [](bool on) { return on ? NSControlStateValueOn : NSControlStateValueOff; };
    for (const LayerUi &l : kLayerUi) {
        if (mw.show[l.id]) mw.show[l.id].state = state(saved[l.id].show);
        mw.overlay[l.id].state = state(saved[l.id].overlay);
        mw.labels[l.id].state = state(saved[l.id].labels);
    }
    labelsFollow();
    mw.contacts.state = state(flag("mapContacts", false));
    mw.lines.state = state(flag("mapPaths", false));
    mw.mine.state = state(flag("mapMine", true));
    [mw.colorBy selectItemAtIndex:number("mapColorBy", 0, 4)];
    mw.listKind.selectedSegment = number("mapListKind", 0, kListKinds - 1);
    int wf = workflow();
    mw.workflow.selectedSegment = wf;
    mw.spotsSection.hidden = wf < 1;
    workflowBars(wf);

    mw.spotLens = wf >= 1 ? lensOfView(quickView()) : 0;
    applyViewFilters();
    refresh();       // the data and the style, the Quick Views' counts
    refreshSpots();  // the feeds start or stop with the Spots layer
}

}  // namespace worldmap
