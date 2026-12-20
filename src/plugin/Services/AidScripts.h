// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' scripts (adif_scripts.h) as you have them: the scripts file, and each script's name and text as they are
// shown. Edit Scripts (Tools/Scripts) and Operating Aids' own menu change them.
//
// Files: ADIFLint-scripts.adi in the plugin config folder (a record for each built-in you changed, hid or removed, and
//        one for each of yours); read again when its date or size changes.
#pragma once

#include "adif_scripts.h"

#include <string>
#include <vector>

namespace aidscripts {

/// The scripts as you have them: the built-ins (as you changed or hid them), then yours; the built-ins alone when there is
/// no file.
std::vector<adif::scripts::Script> all();
/// Writes the scripts file, then tells Operating Aids to follow (adifhost::scriptsChanged).
void save(const std::vector<adif::scripts::Script> &list);
/// Shows or hides a script in Operating Aids, saved; then calls the handler set by setShownChangedHandler.
void setShown(const std::string &id, bool shown);
/// A script's name as it is shown: a built-in's translated until you change it.
std::string titleOf(const adif::scripts::Script &s);
/// A script's text as it is shown: a built-in's in words (phone) translated until you change it.
std::string textOf(const adif::scripts::Script &s);
/// Sets what setShown calls last, so Edit Scripts' list follows (the shell sets it).
void setShownChangedHandler(void (^handler)(void));

}  // namespace aidscripts
