// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Edit Scripts: the task window that adds, changes, hides and removes Operating Aids' scripts (Services/AidScripts.h keeps
// them), the chosen one written out as it would be now, with New QSO's and the station's values.
//
// Hosting:     Operating Aids' menu (adifhost::openEditScripts).
// Identifiers: scripts.window (its frame is kept under it), scripts.name, scripts.when, scripts.style.<style id>,
//              scripts.mode.<mode group id>, scripts.text, scripts.insert.
#pragma once

#include <string>

namespace scriptsui {

/// Edit Scripts, with the script `id` chosen ("": the first; an id not in the list: none).
void cmdEditScripts(const std::string &id = "");
/// A script shown or hidden from Operating Aids (aidscripts::setShown): the list follows while the window shows.
void shownChanged();

}  // namespace scriptsui
