// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Activations & Spots panel: the activators spotted now (POTA, WWFF, other programs through Spothole, ClubsOTA's board) as a
// table, filtered by band, mode and text and marked against the logs (the station worked today on the band, the reference worked);
// a spot used goes to New QSO. Its window made when it first opens.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a normal window (HostKind::Window): its filters are typed in.
// Settings:  spotsProgram, spotsSpotholeProgram (stored keys: never renamed).
// Network:   as it opens, then every minute while it shows (Spothole every 2 minutes, as it asks): api.pota.app, spots.wwff.co,
//            spothole.app or clubsota.app, through Services/Lookup.h.
// See:       docs/USER_GUIDE.md, "Spots".
#pragma once

#include <string>
#include <utility>
#include <vector>

namespace activationsspots {

/// Shows the panel, made the first time, fetches the chosen program's spots, and has the panels told it shows
/// (ADIFPanelShownChanged).
void open();
/// Whether the panel shows, in its own window or in a console frame.
bool shown();
/// Opens the panel, or closes it when it shows. The panel table's close calls it, only when the panel shows (PanelTable.mm).
void toggle();
/// The handler a spot used goes to (double-clicked, or Use in New QSO), with its New QSO fields: CALL, FREQ, BAND, MODE and SUBMODE;
/// SIG and SIG_INFO with POTA_REF or WWFF_REF for a POTA or WWFF spot (adif::programSpotFields); for a Spothole spot, SIG and
/// SIG_INFO, IOTA, and GRIDSQUARE where Spothole knows it (adif::spotholeSpotFields). The shell sets it to New QSO's.
void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields));
/// The active document changed: the spots are marked again while it shows (the shell calls it with the log tools, a quarter of a
/// second after the last change).
void documentChanged();

}  // namespace activationsspots
