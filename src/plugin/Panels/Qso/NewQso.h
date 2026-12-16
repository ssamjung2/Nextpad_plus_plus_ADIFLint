// New QSO's calls for the shell: its command, whether it shows, and what it follows (the radio, a spot, the document, the accounts).
#pragma once

#include <string>
#include <utility>
#include <vector>

namespace newqso {

// Panels/Qso/NewQso.mm
bool qsoVisible();  // its window shows (or its frame in the Operating Console)
void scheduleQsoCheck();  // its values checked again, a moment later
void followRadio();  // the radio's frequency and mode, in the rows it shows
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields);  // a spot picked: New QSO filled from it
void refreshQsoTarget();  // what it is logging to, in its window and the console's status bar
void cmdNewQso();  // New QSO... on the active document
void openPanel();  // shown by the shell (a layout, Start Logging): opened as New QSO... does, or moved with what is typed kept
void toggleNewQso();  // opened, or closed when it shows
void stationChanged();  // the station profile or activation changed: its rows follow

// Panels/Qso/QsoLookup.mm
void updateQsoDetails();  // QSO Details worked out for its contact (only while QSO Details shows)
void refreshLookupAccounts(bool startWithDefault);  // the accounts changed: Look up's callbooks, in their order, and its default

}  // namespace newqso
