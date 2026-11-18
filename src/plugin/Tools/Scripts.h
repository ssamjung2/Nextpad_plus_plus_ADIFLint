// Edit Scripts: the window that adds, changes, hides and removes Operating Aids' scripts (Services/AidScripts keeps
// them), with each one written out as it would be now.
#pragma once

#include <string>

namespace scriptsui {

// Edit Scripts, with that script chosen ("" the first).
void cmdEditScripts(const std::string &id = "");
// A script shown or hidden from Operating Aids (aidscripts::setShown): the list follows while the window shows.
void shownChanged();

}  // namespace scriptsui
