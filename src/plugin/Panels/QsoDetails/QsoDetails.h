// The QSO Details panel: its window, made when it first opens, whose view (QsoDetailsView.h) a frame of the Operating Console shows while it is in the console. A panel of the console (Panels.h).
#pragma once

namespace qsodetails {

bool shown();  // QSO Details is open, in the console or not: worth working out
void open();
void toggle();  // open it, or close it when it shows (the Map's toolbar button)

}  // namespace qsodetails
