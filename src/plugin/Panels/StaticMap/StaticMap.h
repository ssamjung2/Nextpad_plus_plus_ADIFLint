// The Static Map panel: its window, made when it first opens, whose view (StaticMapView.h) a frame of the Operating Console shows while it is in the console. A panel of the console (Panels.h).
#pragma once

namespace staticmap {

void open();
bool shown();  // the Static Map is open, in the console or not
void toggle();  // open it, or close it when it shows (the Map's toolbar button)

}  // namespace staticmap
