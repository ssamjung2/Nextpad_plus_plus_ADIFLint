// What the Static Map draws that the Operating Console keeps (Workspace.mm's setQsoFields and setLookupGrid).
#pragma once

#include <string>
#include <utility>
#include <vector>

namespace workspace {

extern std::vector<std::pair<std::string, std::string>> gQsoFields;
extern std::string gLookupGrid, gLookupGridCall;  // the lookup's grid square for a call (setLookupGrid)

}  // namespace workspace
