// TQSL (TrustedQSL, which signs QSOs for LoTW) on this Mac: its folder, the application and its Station Locations.
#pragma once

#include <string>
#include <vector>

namespace tqsl {

// TQSL's folder, the one holding its certificates (certs/user): $TQSLDIR, else ~/.tqsl, else
// the older Application Support folder; "" when none has them.
std::string folder();
// The TQSL application, or "" when it is not installed (Settings can name it).
std::string application();
// TQSL's Station Locations (station_data in its folder), by name, for a profile to choose from.
std::vector<std::string> locationNames();

}  // namespace tqsl
