// What New QSO's two files share, from ADIFLint.mm's file scope (see PluginState.h).
#pragma once

#include "adif_facts.h"

#include <string>
#include <vector>

namespace pluginstate {

// The lookup's last facts, for QSO Details (NewQso.mm; used by QsoLookup.mm).
struct DetailsLookup {
    std::string call, name, qth, state, country;
    std::vector<adif::LookupFact> facts;
};
extern DetailsLookup gDetailsLookup;

// QsoLookup.mm; used by NewQso.mm:
void showLookupInfo();
void scheduleLookup();

}  // namespace pluginstate
