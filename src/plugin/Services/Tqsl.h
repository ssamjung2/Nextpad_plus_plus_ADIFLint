// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// TQSL (TrustedQSL, which signs QSOs for LoTW) on this Mac: its folder, the application and its Station Locations. Nothing
// here runs TQSL: Upload to LoTW (Tools/Uploads.mm) runs it, and TQSL sends what it signs to LoTW itself.
//
// Settings:  tqslPath (the program, when Upload to LoTW's Choose… names it).
// Threading: folder and locationNames read TQSL's files only, and Settings' status snapshot calls them on its own queue;
//            application reads a setting: main thread.
#pragma once

#include <string>
#include <vector>

namespace tqsl {

/// TQSL's folder, the one holding its certificates (certs/user): $TQSLDIR, else ~/.tqsl, else the Application Support folder
/// older Mac builds used; "" when none has them.
std::string folder();
/// The TQSL program: the tqslPath setting, else tqsl inside /Applications/TrustedQSL/tqsl.app or /Applications/tqsl.app; ""
/// when none is there.
std::string application();
/// TQSL's Station Locations (station_data in its folder), by name, for a profile to choose from.
std::vector<std::string> locationNames();

}  // namespace tqsl
