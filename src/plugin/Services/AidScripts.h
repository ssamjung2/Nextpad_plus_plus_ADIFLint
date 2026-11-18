// Operating Aids' scripts (adif_scripts.h) as you have them: the scripts file (ADIFLint-scripts.adi in the config folder),
// and each script's name and text as they are shown. Edit Scripts (Tools/Scripts) changes them.
#pragma once

#include "adif_scripts.h"

#include <string>
#include <vector>

namespace aidscripts {

std::vector<adif::scripts::Script> all();                  // as you have them (the built-ins when there is no file)
void save(const std::vector<adif::scripts::Script> &list);  // then Operating Aids follow (adifhost::scriptsChanged)
void setShown(const std::string &id, bool shown);           // then Edit Scripts' list follows (the handler below)
// A script's name and text as they are shown: a built-in's translated until you change it.
std::string titleOf(const adif::scripts::Script &s);
std::string textOf(const adif::scripts::Script &s);
// What setShown calls last: Edit Scripts' list follows (the shell sets it).
void setShownChangedHandler(void (^handler)(void));

}  // namespace aidscripts
