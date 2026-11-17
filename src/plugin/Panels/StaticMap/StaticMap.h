// The Static Map panel: its window, made when it first opens, whose view (StaticMapView.h) a frame of the Operating Console shows while it is docked. A panel of the console (Panels.h).
#pragma once

namespace staticmap {

void open();
bool shown();  // the Static Map is open, docked or not
void toggle();  // open it, or close it when it shows (the Map's toolbar button)

}  // namespace staticmap
