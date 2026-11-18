// The running contest, as the Contest window (Tools/Contest) started it: what New QSO asks for and writes, and what
// Operating Aids say, read from its settings.
#pragma once

#include "adif_contest.h"

#include <string>

namespace runningcontest {

adif::ContestSetup setup();  // the running contest (preset None when there is none)
std::string label();         // "ARRL Field Day, sending 1D IL", or ""
// How its settings name a contest, and whether a defined one is a QSO party (the Contest window's too).
adif::ContestPreset presetFrom(const std::string &s);
bool isParty(const adif::ContestSetup &s);

}  // namespace runningcontest
