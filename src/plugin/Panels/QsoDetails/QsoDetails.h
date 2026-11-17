// The QSO Details panel: its window, made when it first opens, whose view (QsoDetailsView.h) a frame of the Operating Console shows while it is docked. A panel of the console (Panels.h).
#pragma once

namespace qsodetails {

bool shown();  // QSO Details is open, docked or not: worth working out
void open();
void toggle();  // open it, or close it when it shows (the Map's toolbar button)

}  // namespace qsodetails
