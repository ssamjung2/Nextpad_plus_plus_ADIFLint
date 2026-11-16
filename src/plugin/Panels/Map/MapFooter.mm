// The Map's footer: what is under the pointer; and the map centred on what was chosen.
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/Strings.h"

namespace worldmap {

// ── The footer: what is under the pointer, and the workflow's state ──

void showHover(const std::string &text) {
    mw.hover.stringValue = ADIFString(text);
    mw.hover.toolTip = mw.hover.stringValue;
}

// The map centred on what was chosen, at the zoom it has.
void centerChosen() {
    ADIFMapHit h = mw.view.selectedHit;
    double lat = 0, lon = 0;
    std::string name;
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) lat = mw.view.spots[h.index].lat, lon = mw.view.spots[h.index].lon;
    else if (h.kind == ADIFMapHit::Spotter && h.index < mw.view.spotters.size()) lat = mw.view.spotters[h.index].lat, lon = mw.view.spotters[h.index].lon;
    else [mw.view selectedPlace:&lat lon:&lon name:&name];
    [mw.view centerOnLon:lon lat:lat];
}

}  // namespace worldmap
