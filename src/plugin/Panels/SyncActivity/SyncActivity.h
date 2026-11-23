// Sync Activity: the panel that shows what Capture hears (Services/Capture.h), where each QSO went and what Sync is doing.
#pragma once

namespace syncactivity {

void cmdMonitor();           // Sync Activity: the panel (its own window, or a frame of the Operating Console)
bool shown();                // it shows, in the console or not
void closePanel();

}  // namespace syncactivity
