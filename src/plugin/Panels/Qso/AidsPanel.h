// Operating Aids as a panel of its own, and the scripts' variables: the shell's calls (content reaches them through adifhost::).
#pragma once

#include "adif_scripts.h"

namespace aidspanel {

// Operating Aids as a panel of its own (beside the Map, or a tab in the console).
bool aidsPanelShown();
void openAidsPanel();
void closeAidsPanel();
// The scripts' variables now (adif_scripts.h): New QSO's fields, your station's and its profile's Station Facts, the running
// contest's exchange. Scripts changed: Operating Aids follow.
adif::scripts::Values scriptValues();
void scriptsChanged();

}  // namespace aidspanel
