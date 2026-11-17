// What Services/Tqsl.mm shares with Upload to LoTW (Tools/Uploads.mm): TQSL's path and its files as read.
#pragma once

#include "adif_qsl.h"

#include <string>
#include <vector>

namespace tqsl {

std::string tqslPath();  // as application()
std::vector<adif::TqslLocation> tqslStationData(std::string *file = nullptr);
std::vector<std::string> tqslCertificates(std::string *file = nullptr);

}  // namespace tqsl
