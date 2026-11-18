// Activations & Spots: the activators and stations spotted now (POTA, WWFF, Spothole, ClubsOTA), as a table marked against
// your logs; its window made when it first opens. A panel of the console (Panels.h).
#pragma once

#include <string>
#include <utility>
#include <vector>

namespace activationsspots {

void open();
bool shown();   // Activations & Spots is open (its window or its frame)
void toggle();  // open it, or close it when it shows
// Called with a spot's New QSO fields (CALL, FREQ, BAND, MODE, SUBMODE, SIG, SIG_INFO, POTA_REF).
void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields));
// The active document changed: the spots are marked again while it shows (the shell calls it with the log tools).
void documentChanged();

}  // namespace activationsspots
