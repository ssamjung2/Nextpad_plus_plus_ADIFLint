// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What Services/Tqsl.mm shares with Upload to LoTW (Tools/Uploads.mm): TQSL's path and its files as read.
#pragma once

#include "adif_qsl.h"

#include <string>
#include <vector>

namespace tqsl {

/// The TQSL program's path, as application() gives it.
std::string tqslPath();
/// TQSL's Station Locations, from station_data in its folder; `*file`, when given, is set to the file read.
std::vector<adif::TqslLocation> tqslStationData(std::string *file = nullptr);
/// The callsigns of TQSL's certificates, from certs/user in its folder; `*file`, when given, is set to the file read.
std::vector<std::string> tqslCertificates(std::string *file = nullptr);

}  // namespace tqsl
