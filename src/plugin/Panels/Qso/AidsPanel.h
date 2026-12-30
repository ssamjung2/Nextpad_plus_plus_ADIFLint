// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// “Elmer” Operating Aids as a panel of its own, and the scripts' variables: the calls the shell makes (content reaches them through
// adifhost::, Foundation/PluginHost.h). The aids follow the contact in New QSO, for what you are doing (Everyday, Hunting, Activating or
// a satellite's pass).
//
// Hosting:   a panel of the console (Windowing/Panels.h, id aids); its own window a floating panel (HostKind::FloatingPanel: links
//            to press, nothing to type), hidden while Nextpad++ is inactive.
// Settings:  aidsLevel, aidsTiming, aidsTopicsOff and aidsHistory for each activity ("aidsLevelSocial"); aidsOpportunities,
//            aidsScriptsMode, aidsDismissed, aidsTextSize, aidsLayout, aidsFont, aidsColour (stored keys: never renamed).
// See:       docs/reference/operating-aids.md, "“Elmer” Operating Aids".
#pragma once

#include "adif_scripts.h"

namespace aidspanel {

/// Whether the panel shows, in its own window or in a console frame; false until it is first opened.
bool aidsPanelShown();
/// Shows the panel, made the first time, with the aids for New QSO's call; before New QSO is made, why there are none.
void openAidsPanel();
/// Closes the panel when it shows (in the console, its frame).
void closeAidsPanel();
/// Whether the aids are for a satellite now (the harness's activity, else what is going on).
bool aidsSatelliteInHand();
/// The scripts' variables (adif_scripts.h) as things stand: New QSO's fields (the call's name and QTH from your last QSO with them
/// when New QSO has none), your station's and its profile's Station Facts, the running contest's exchange. Edit Scripts writes its
/// scripts out with them too.
adif::scripts::Values scriptValues();
/// The scripts or the station's profile changed: the aids follow, once New QSO is made.
void scriptsChanged();

}  // namespace aidspanel
